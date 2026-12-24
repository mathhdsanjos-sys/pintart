-- Pintart: multiple independent working periods per day. Existing settings and bookings are untouched.
-- The old start/end fields remain the compatibility envelope, while periods define bookable time.
create or replace function pintart_private.valid_work_periods(h jsonb)
returns boolean language plpgsql immutable set search_path to '' as $$
declare r jsonb; prev_end text; first_start text; last_end text; n integer;
begin
 if not (h ? 'periods') then return true; end if;
 if jsonb_typeof(h->'periods') is distinct from 'array' then return false;end if;
 n:=jsonb_array_length(h->'periods');if n<1 or n>8 then return false;end if;
 for r in select value from jsonb_array_elements(h->'periods') loop
  if jsonb_typeof(r) is distinct from 'object'
    or coalesce(r->>'start','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    or coalesce(r->>'end','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    or r->>'start'>=r->>'end' or (prev_end is not null and prev_end>=r->>'start') then return false;end if;
  first_start:=coalesce(first_start,r->>'start');prev_end:=r->>'end';last_end:=prev_end;
 end loop;
 return first_start is not distinct from h->>'start' and last_end is not distinct from h->>'end';
end $$;

CREATE OR REPLACE FUNCTION pintart_private.working_hours(cfg jsonb, d date)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare h jsonb; days_text text; wd text;
begin
 if d is null then return null;end if;
 select q.value into h from jsonb_array_elements(coalesce(cfg->'agendaExceptions','[]'::jsonb)) q(value) where q.value->>'date'=d::text limit 1;
 if h is not null then
  if h->'enabled'='true'::jsonb then return jsonb_build_object('start',h->>'start','end',h->>'end','periods',coalesce(h->'periods',jsonb_build_array(jsonb_build_object('start',h->>'start','end',h->>'end'))));end if;
  return null;
 end if;
 if cfg ? 'weeklyHours' then
  h:=cfg->'weeklyHours'->(extract(dow from d)::integer::text);
  if h->'enabled'='true'::jsonb then return jsonb_build_object('start',h->>'start','end',h->>'end','periods',coalesce(h->'periods',jsonb_build_array(jsonb_build_object('start',h->>'start','end',h->>'end'))));end if;
  return null;
 end if;
 days_text:=translate(lower(coalesce(cfg->>'days','segunda, quarta e quinta')), 'áàãâéêíóôõúç','aaaaeeiooouc');
 days_text:=regexp_replace(regexp_replace(days_text,'-feira','','g'),'\s+e\s+',',','g');
 wd:=(array['domingo','segunda','terca','quarta','quinta','sexta','sabado'])[extract(dow from d)::integer+1];
 if days_text !~ '^\s*(domingo|segunda|terca|quarta|quinta|sexta|sabado)(\s*,\s*(domingo|segunda|terca|quarta|quinta|sexta|sabado))*\s*$'
   or not exists(select 1 from unnest(string_to_array(days_text,',')) x where trim(x)=wd) then return null;end if;
 return jsonb_build_object('start',coalesce(cfg->>'start','09:00'),'end',coalesce(cfg->>'end','18:00'),'periods',jsonb_build_array(jsonb_build_object('start',coalesce(cfg->>'start','09:00'),'end',coalesce(cfg->>'end','18:00'))));
end $function$;

create or replace function pintart_private.slot_fits_work_period(p jsonb,d date,t time,dur integer,grid boolean)
returns boolean language sql immutable set search_path to '' as $$
 select coalesce(d is not null and t is not null and dur>0 and exists(
   select 1 from jsonb_array_elements(coalesce(pintart_private.working_hours(p->'settings',d)->'periods','[]'::jsonb)) r
   where t>=(r->>'start')::time and d+t+dur*interval '1 minute'<=d+(r->>'end')::time
    and (not grid or mod(extract(epoch from t-(r->>'start')::time)::numeric,1800)=0)),false)
$$;
create or replace function pintart_private.work_slot_starts(p jsonb,d date,dur integer)
returns setof timestamp without time zone language sql immutable set search_path to '' as $$
 select g.t from jsonb_array_elements(coalesce(pintart_private.working_hours(p->'settings',d)->'periods','[]'::jsonb)) r
 cross join lateral generate_series(d+(r->>'start')::time,d+(r->>'end')::time-dur*interval '1 minute',interval '30 minutes') g(t)
 where dur>0 order by g.t
$$;
revoke all on function pintart_private.valid_work_periods(jsonb),pintart_private.slot_fits_work_period(jsonb,date,time,integer,boolean),pintart_private.work_slot_starts(jsonb,date,integer) from public,anon,authenticated;

CREATE OR REPLACE FUNCTION pintart_private.day_capacity(p jsonb, d date)
 RETURNS numeric
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select coalesce(sum(greatest(0,extract(epoch from (r->>'end')::time-(r->>'start')::time)/60-
 coalesce((select sum(greatest(0,extract(epoch from least((r->>'end')::time,(b->>'end')::time)-greatest((r->>'start')::time,(b->>'start')::time))/60))
 from jsonb_array_elements(coalesce(p#>'{settings,agendaBlocks}','[]'::jsonb)) b where b->>'date'=d::text),0))),0)
 from jsonb_array_elements(coalesce(pintart_private.working_hours(p->'settings',d)->'periods','[]'::jsonb)) r
$function$;

CREATE OR REPLACE FUNCTION pintart_private.priority_allows_new(p jsonb, cid text, d date)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare today date:=(now() at time zone 'America/Sao_Paulo')::date;
  start_at time; end_at time; capacity numeric; recurrent numeric; target integer;
begin
  if p#>'{settings,portalPriority}' is distinct from 'true'::jsonb
    or pintart_private.client_recurring(cid,today+1)
    or d<=today+pintart_private.priority_release_days(p) then return true; end if;
  -- A malformed setting cannot grant a larger preference or crash queue processing.
  target:=case when coalesce(p#>>'{settings,priority}','') ~ '^([0-9]|[1-9][0-9]|100)$'
    then (p#>>'{settings,priority}')::integer else 80 end;
  if target=0 then return true; end if;
  start_at:=pintart_private.day_start(p,d);
  end_at:=pintart_private.day_end(p,d);
  capacity:=pintart_private.day_capacity(p,d);
  if capacity<=0 then return false; end if;
  -- Count only time actually inside the day's working hours, for clients
  -- with a previous completed visit. Unapproved requests are not capacity.
  select coalesce(sum(greatest(0,extract(epoch from
    (least(d+(r->>'end')::time,a.appointment_date+a.start_time+a.duration_minutes*interval '1 minute')
     -greatest(d+(r->>'start')::time,a.appointment_date+a.start_time)))/60)),0)
   into recurrent from pintart_core.appointments a
   cross join lateral jsonb_array_elements(coalesce(pintart_private.working_hours(p->'settings',d)->'periods','[]'::jsonb)) r
   where a.appointment_date=d and a.status in ('Pendente','Confirmado','Concluído')
    and pintart_private.client_recurring(a.client_id,least(d,today+1));
  return recurrent*100>=capacity*target;
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_slot_available(p jsonb, d date, t time without time zone, dur integer)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select t is not null
    and d+t > now() at time zone 'America/Sao_Paulo'
    and pintart_private.slot_fits_work_period(p,d,t,dur,true)
    and not pintart_private.slot_is_blocked(p,d,t,dur)
    and not exists(select 1 from pintart_core.appointments a
      where a.status in ('Pendente','Confirmado','Concluído')
      and a.slot && tsrange(d+t,d+t+dur*interval '1 minute','[)'));
$function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_change_slot(p jsonb, aid text, d date, t time without time zone, dur integer)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select t is not null and d+t > now() at time zone 'America/Sao_Paulo'
    and pintart_private.slot_fits_work_period(p,d,t,dur,true)
    and not pintart_private.slot_is_blocked(p,d,t,dur)
    and not exists(select 1 from pintart_core.appointments a where a.id<>aid
      and a.status in ('Pendente','Confirmado','Concluído') and a.slot && tsrange(d+t,d+t+dur*interval '1 minute','[)'))
$function$;

CREATE OR REPLACE FUNCTION pintart_private.manual_wait_candidates(p jsonb, w pintart_private.portal_waitlist, dur integer)
 RETURNS text[]
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(array_agg(to_char(t,'HH24:MI') order by t),'{}'::text[])
 from pintart_private.work_slot_starts(p,w.desired_date,dur) x(t)
 where (cardinality(w.desired_times)=0 or to_char(t,'HH24:MI')=any(w.desired_times))
 and (w.desired_time is null or t::time=w.desired_time)
 and (w.period='any' or w.period='morning' and t::time<'12:00'::time or w.period='afternoon' and t::time>='12:00'::time)
 and pintart_private.portal_slot_available(p,w.desired_date,t::time,dur)
 and not exists(select 1 from pintart_private.portal_requests r where r.status='Solicitado' and r.appointment_date=w.desired_date
 and tsrange(r.appointment_date+r.start_time,r.appointment_date+r.start_time+r.duration_minutes*interval '1 minute','[)') && tsrange(t,t+dur*interval '1 minute','[)'))
 and not exists(select 1 from pintart_private.portal_waitlist o cross join lateral unnest(case when cardinality(o.offer_times)>0 then o.offer_times else array[to_char(o.offer_time,'HH24:MI')] end) z(ot)
 where o.id is distinct from w.id and o.status='Ofertada' and o.expires_at>now() and coalesce(o.offer_date,o.desired_date)=w.desired_date
 and (o.client_id=w.client_id or tsrange(coalesce(o.offer_date,o.desired_date)+z.ot::time,coalesce(o.offer_date,o.desired_date)+z.ot::time+o.offer_duration*interval '1 minute','[)') && tsrange(t,t+dur*interval '1 minute','[)')))
$function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_dispatch(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid := (select auth.uid()); cid text; p jsonb; v integer; d date; t time; sid text;
  quote jsonb; duration integer; price numeric; req pintart_private.portal_requests%rowtype; result jsonb;
  appt_id text; ref text; ref_title text; auto_result jsonb; required_amount numeric := 0; admin_action boolean := action in ('admin_list','admin_decide');
begin
  if uid is null then raise exception 'Entre na sua conta.' using errcode='42501'; end if;
  if admin_action then
    if not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2' then
      raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501';
    end if;
  elsif pintart_private.portal_identity() is null then
    raise exception 'Conta não vinculada a uma cliente autorizada.' using errcode='42501';
  end if;

  -- Serialize requests/decisions with canonical administrative writes. Other
  -- transactions only read the last committed projection.
  if action in ('request','admin_decide','cancel') then
    perform 1 from pintart_private.state_head where id=1 for update;
    select payload,version into strict p,v from public.pintart_state where id=1;
  else
    perform 1 from pintart_private.state_head where id=1 for share;
    select payload,version into strict p,v from public.pintart_state where id=1;
  end if;
  if not admin_action then
    cid:=pintart_private.portal_identity();
    if cid is null then raise exception 'Conta não vinculada a uma cliente autorizada.' using errcode='42501'; end if;
  end if;
  if action='catalog' then
    return jsonb_build_object('open',coalesce(p#>>'{settings,publicOpen}','false')='true',
      'today',(now() at time zone 'America/Sao_Paulo')::date,
      'name',(select name from pintart_core.clients where id=cid),
      'recurring',pintart_private.client_recurring(cid,(now() at time zone 'America/Sao_Paulo')::date+1),
      'priority_enabled',coalesce(p#>'{settings,portalPriority}'='true'::jsonb,false),
      'release_days',pintart_private.priority_release_days(p),
      'services',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'category',s.category,'price',coalesce((select pr.price from pintart_core.price_revisions pr where pr.service_id=s.id and pr.effective_date<=(now() at time zone 'America/Sao_Paulo')::date order by pr.effective_date desc limit 1),s.base_price),
        'duration',s.duration_minutes,'description',left(coalesce((select j->>'description' from jsonb_array_elements(p->'services') j where j->>'id'=s.id),''),1200),
        'approval_mode',pintart_private.portal_approval_mode(p,s.id),'category_order',pintart_private.portal_category_order(p,s.id),
        'photos',coalesce((select jsonb_agg(f.item order by f.ordinal) from
          (select jsonb_build_object('id',g.row_id,'title',left(g.attributes->>'name',150),'image',left(g.attributes->>'image',2000)) item,g.ordinal
           from pintart_core.flex_records g where g.collection='gallery' and g.attributes->>'serviceId'=s.id and coalesce(g.attributes->>'galleryRole','')<>'inspiration' and g.attributes->'active'='true'::jsonb
           and g.attributes->>'image'~'^https://[^[:space:]]+$' order by g.ordinal limit 12) f),'[]'::jsonb)) || pintart_private.catalog_addon_config(p,s.id,(now() at time zone 'America/Sao_Paulo')::date) order by pintart_private.portal_category_order(p,s.id),s.category,s.name)
        from pintart_core.services s where s.active and pintart_private.portal_category_visible(p,s.id)),'[]'::jsonb));
  elsif action='mine' then
    return jsonb_build_object('cashback',(select cashback from pintart_core.clients where id=cid),
      'appointments',coalesce((select jsonb_agg(x order by x->>'date' desc,x->>'time' desc) from
        (select jsonb_build_object('id',a.id,'service',s.name,'date',a.appointment_date,'time',to_char(a.start_time,'HH24:MI'),'price',a.price,'status',a.status) x
         from pintart_core.appointments a join pintart_core.services s on s.id=a.service_id where a.client_id=cid
         order by a.appointment_date desc,a.start_time desc limit 100) q),'[]'::jsonb),
      'requests',coalesce((select jsonb_agg(x order by x->>'created_at' desc) from
        (select jsonb_build_object('id',r.id,'service',r.service_name,'date',r.appointment_date,'time',to_char(r.start_time,'HH24:MI'),'price',r.price,'status',r.status,'addons',coalesce((select jsonb_agg(z-array['recipe','kit']) from jsonb_array_elements(r.addons) z),'[]'::jsonb),'created_at',r.created_at) x
         from pintart_private.portal_requests r where r.client_id=cid order by r.created_at desc limit 100) q),'[]'::jsonb));
  elsif action in ('slots','request') then
    sid:=args->>'service_id'; d:=(args->>'date')::date;
    quote:=pintart_private.portal_quote_addons(p,cid,sid,d,args->'addons');
    duration:=(quote->>'duration')::integer; price:=(quote->>'price')::numeric;
    if action='slots' then
      if not pintart_private.priority_allows_new(p,cid,d) then
        return (quote-'addons')||jsonb_build_object('slots','[]'::jsonb,'priority_limited',true,'release_date',d-pintart_private.priority_release_days(p));
      end if;
      select coalesce(jsonb_agg(to_char(x,'HH24:MI') order by x),'[]'::jsonb) into result
      from pintart_private.work_slot_starts(p,d,duration) x
      where pintart_private.portal_slot_bookable(p,cid,d,x::time,duration);
      return (quote-'addons')||jsonb_build_object('slots',result);
    end if;
    if coalesce(args->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário inválido.' using errcode='22023'; end if;
    t:=(args->>'time')::time;
    -- Honor an already issued offer if the preference rules were edited later.
    if not pintart_private.priority_allows_new(p,cid,d) and not exists(
      select 1 from pintart_private.portal_waitlist w where w.client_id=cid
        and w.service_id=sid and coalesce(w.offer_date,w.desired_date)=d and w.offer_time=t and w.offer_duration=duration
        and w.offer_price=price and w.status='Ofertada' and w.expires_at>now()
        and pintart_private.wait_enabled(p)
    ) then raise exception 'Data em janela de preferência para clientes recorrentes. Consulte a lista de espera.' using errcode='22023'; end if;
    if not coalesce(pintart_private.portal_slot_bookable(p,cid,d,t,duration),false) then raise exception 'Horário indisponível. Atualize as vagas.' using errcode='22023'; end if;
    if args->>'price' is null or args->>'duration' is null or (args->>'price')::numeric<>price or (args->>'duration')::integer<>duration then
      raise exception 'Preço ou duração atualizado. Consulte os horários novamente.' using errcode='22023';
    end if;
    if (select count(*) from pintart_private.portal_requests r where r.client_id=cid and r.status='Solicitado' and r.appointment_date>= (now() at time zone 'America/Sao_Paulo')::date)>=3 then
      raise exception 'Você já tem três solicitações pendentes. Aguarde o retorno.' using errcode='22023';
    end if;
    if (select count(*) from pintart_private.portal_requests r where r.client_id=cid and r.created_at>now()-interval '24 hours')>=10 then
      raise exception 'Limite de solicitações atingido. Tente amanhã.' using errcode='22023';
    end if;
    ref:=nullif(args->>'inspiration_id','');
    if ref is not null then ref_title:=pintart_private.portal_inspiration(sid,ref,cid);
      if ref_title is null then raise exception 'A inspiração não corresponde a este serviço ou não está mais publicada. Atualize o catálogo.' using errcode='22023';end if;
    end if;
    insert into pintart_private.portal_requests(owner_uid,client_id,service_id,service_name,appointment_date,start_time,duration_minutes,price,inspiration_id,inspiration_title,addons,reminder_text)
    values(uid,cid,sid,quote->>'name',d,t,duration,price,ref,ref_title,quote->'addons',pintart_private.portal_reminder(p,sid,args->'reminder_ack')) returning * into req;
    auto_result:=pintart_private.portal_auto_confirm(req.id);
    return coalesce(auto_result,jsonb_build_object('id',req.id,'status',req.status,'confirmed',false));
  elsif action='cancel' then
    update pintart_private.portal_requests r set status='Cancelado',decided_at=now(),decided_by=uid
      where r.id=(args->>'id')::uuid and r.client_id=cid and r.status='Solicitado';
    if not found then raise exception 'Solicitação não encontrada ou já finalizada.' using errcode='22023'; end if;
    return jsonb_build_object('status','Cancelado');
  elsif action='admin_list' then
    return coalesce((select jsonb_agg(x order by x->>'date',x->>'time') from
      (select jsonb_build_object('id',r.id,'client',coalesce(c.name,'Cadastro indisponível'),'service',r.service_name,'date',r.appointment_date,'time',to_char(r.start_time,'HH24:MI'),
        'duration',r.duration_minutes,'price',r.price,'status',r.status,'inspiration_title',r.inspiration_title,'addons',r.addons,'reminder_text',r.reminder_text,'requires_review',coalesce(c.no_show_count>=coalesce((p#>>'{settings,maxNoShow}')::integer,3),true)) x
       from pintart_private.portal_requests r left join pintart_core.clients c on c.id=r.client_id where r.status='Solicitado'
       order by r.appointment_date,r.start_time limit 100) q),'[]'::jsonb);
  elsif action='admin_decide' then
    if args->>'decision' not in ('approve','reject') or args->>'decision' is null then raise exception 'Decisão inválida.' using errcode='22023'; end if;
    select * into req from pintart_private.portal_requests r where r.id=(args->>'id')::uuid and r.status='Solicitado' for update;
    if not found then raise exception 'Solicitação já finalizada.' using errcode='22023'; end if;
    if args->>'decision'='reject' then
      update pintart_private.portal_requests set status='Recusado',decided_at=now(),decided_by=uid where id=req.id;
      return jsonb_build_object('status','Recusado');
    end if;
    if args->>'version' is null or (args->>'version')::integer<>v then raise exception 'Painel desatualizado. Recarregue antes de aprovar.' using errcode='40001'; end if;
    if not pintart_private.portal_owner_ok(req.client_id,req.owner_uid)
      then raise exception 'Conta da cliente não está mais autorizada.' using errcode='22023'; end if;
    quote:=pintart_private.portal_quote_addons(p,req.client_id,req.service_id,req.appointment_date,req.addons);
    duration:=(quote->>'duration')::integer; price:=(quote->>'price')::numeric;
    if duration<>req.duration_minutes or price<>req.price or quote->'addons' is distinct from req.addons then raise exception 'Preço ou duração mudou. Recuse e solicite um novo pedido.' using errcode='22023'; end if;
    if not coalesce(pintart_private.portal_slot_available(p,req.appointment_date,req.start_time,duration),false) then raise exception 'Horário não está mais disponível.' using errcode='22023'; end if;
    if p#>>'{settings,noShowAction}'='Exigir sinal' and exists(select 1 from pintart_core.clients c where c.id=req.client_id and c.no_show_count>=coalesce((p#>>'{settings,maxNoShow}')::integer,3)) then
      if not pintart_private.portal_pix_config(p) then
        raise exception 'Cliente exige sinal. Configure e ative o Pix no portal ou trate manualmente.' using errcode='22023';
      end if;
      required_amount:=round(price*(p#>>'{settings,signal}')::numeric/100,2);
      if required_amount<=0 then raise exception 'Valor do sinal inválido. Trate manualmente.' using errcode='22023'; end if;
    end if;
    appt_id:=gen_random_uuid()::text;
    p:=jsonb_set(p,'{appointments}',(p->'appointments')||jsonb_build_array(jsonb_build_object(
      'id',appt_id,'client',req.client_id,'service',req.service_id,'date',req.appointment_date,
      'time',to_char(req.start_time,'HH24:MI'),'duration',duration,'price',price,'status',case when required_amount>0 then 'Pendente' else 'Confirmado' end,
      'extras',0,'notes','Solicitação do portal'||case when req.inspiration_title is not null then ' · Inspiração: '||req.inspiration_title else '' end,'inspiration',coalesce(req.inspiration_id,''),'addons',req.addons,'reminderText',req.reminder_text)||case when required_amount>0 then jsonb_build_object('portalSignalRequired',required_amount) else '{}'::jsonb end));
    update public.pintart_state set payload=p,version=v+1 where id=1 and version=v;
    if not found then raise exception 'Painel desatualizado.' using errcode='40001'; end if;
    update pintart_private.portal_requests set status='Aprovado',appointment_id=appt_id,decided_at=now(),decided_by=uid where id=req.id;
    return jsonb_build_object('status','Aprovado','appointment_id',appt_id,'awaiting_signal',required_amount>0);
  end if;
  raise exception 'Operação inválida.' using errcode='22023';
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_workflow(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=(select auth.uid()); cid text; p jsonb; v integer; base jsonb; out_rows jsonb;
  r pintart_private.portal_changes%rowtype; a pintart_core.appointments%rowtype; ap jsonb;
  d date; t time; q jsonb; paid numeric; required numeric; amount numeric; k text;
  today date:=(now() at time zone 'America/Sao_Paulo')::date;
  admin_action boolean:=action in ('admin_list','admin_decide');
begin
  if action not in ('mine','pix_details','change_slots','change_request','withdraw_change','admin_list','admin_decide') then
    return pintart_private.portal_dispatch(action,args);
  end if;
  if uid is null then raise exception 'Entre na sua conta.' using errcode='42501'; end if;
  if admin_action then
    if not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2'
    then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501'; end if;
  else
    cid:=pintart_private.portal_identity();
    if cid is null then raise exception 'Conta não vinculada a uma cliente autorizada.' using errcode='42501'; end if;
  end if;
  if action in ('change_request','withdraw_change','admin_decide') then
    perform 1 from pintart_private.state_head where id=1 for update;
    select payload,version into strict p,v from public.pintart_state where id=1;
  else
    perform 1 from pintart_private.state_head where id=1 for share;
    select payload,version into strict p,v from public.pintart_state where id=1;
  end if;
  if not admin_action then
    cid:=pintart_private.portal_identity();
    if cid is null then raise exception 'Conta não vinculada a uma cliente autorizada.' using errcode='42501'; end if;
  end if;
  if action='mine' then
    base:=pintart_private.portal_dispatch('mine',args);
    select coalesce(jsonb_agg(x||jsonb_build_object(
      'signal_required',coalesce((apj->>'portalSignalRequired')::numeric,0),
      'signal_received',pintart_private.net_pix_advance(p,x->>'id'),
      'can_change',x->>'status' in ('Pendente','Confirmado') and (x->>'date')::date+(x->>'time')::time>now() at time zone 'America/Sao_Paulo'
        and not exists(select 1 from pintart_private.portal_changes c where c.appointment_id=x->>'id' and c.status='Solicitado'),
      'can_pix',pintart_private.portal_pix_config(p) and x->>'status' in ('Pendente','Confirmado') and (x->>'date')::date+(x->>'time')::time>now() at time zone 'America/Sao_Paulo'
        and (x->>'price')::numeric>0
        and not exists(select 1 from jsonb_array_elements(p->'ledger') l where l->>'pixAdvanceFor'=x->>'id')
        and not exists(select 1 from pintart_private.portal_changes c where c.appointment_id=x->>'id' and c.status='Solicitado' and c.kind='cancel')
    ) order by ord),'[]'::jsonb) into out_rows
    from jsonb_array_elements(base->'appointments') with ordinality as items(x,ord)
    join lateral (select j apj from jsonb_array_elements(p->'appointments') j where j->>'id'=x->>'id') t on true;
    base:=jsonb_set(base,'{appointments}',out_rows);
    select coalesce(jsonb_agg(x order by x->>'created_at' desc),'[]'::jsonb) into out_rows from (
      select jsonb_build_object('id',c.id,'appointment_id',c.appointment_id,'kind',c.kind,'service',s.name,
       'old_date',c.old_date,'old_time',to_char(c.old_time,'HH24:MI'),'date',coalesce(c.new_date,c.old_date),'time',to_char(coalesce(c.new_time,c.old_time),'HH24:MI'),
       'status',c.status,'created_at',c.created_at) x
      from pintart_private.portal_changes c join pintart_core.appointments a0 on a0.id=c.appointment_id
      join pintart_core.services s on s.id=a0.service_id
      where c.client_id=cid and a0.client_id=cid order by c.created_at desc limit 100
    ) z;
    return base||jsonb_build_object('changes',out_rows);
  elsif action='admin_list' then
    base:=pintart_private.portal_dispatch(action,args);
    select coalesce(jsonb_agg(x order by x->>'created_at'),'[]'::jsonb) into out_rows from (
      select jsonb_build_object('id',c.id,'kind',c.kind,'client',cl.name,'service',s.name,'date',coalesce(c.new_date,c.old_date),
        'time',to_char(coalesce(c.new_time,c.old_time),'HH24:MI'),'old_date',c.old_date,'old_time',to_char(c.old_time,'HH24:MI'),
        'price',a0.price,'duration',a0.duration_minutes,'status',c.status,'created_at',c.created_at,
        'signal_received',pintart_private.net_pix_advance(p,a0.id),'appointment_id',a0.id) x
      from pintart_private.portal_changes c join pintart_core.appointments a0 on a0.id=c.appointment_id
      join pintart_core.clients cl on cl.id=a0.client_id join pintart_core.services s on s.id=a0.service_id
      where c.status='Solicitado' order by c.created_at limit 100
    ) z;
    return out_rows||base;
  elsif action='withdraw_change' then
    update pintart_private.portal_changes set status='Cancelado',decided_at=now(),decided_by=uid
      where id=(args->>'id')::uuid and client_id=cid and status='Solicitado';
    if not found then raise exception 'Solicitação não encontrada ou já finalizada.' using errcode='22023'; end if;
    return jsonb_build_object('status','Cancelado');
  elsif action='admin_decide' then
    select * into r from pintart_private.portal_changes where id=(args->>'id')::uuid for update;
    if not found then return pintart_private.portal_dispatch(action,args); end if;
    if r.status<>'Solicitado' then raise exception 'Solicitação já finalizada.' using errcode='22023'; end if;
    if args->>'decision'='reject' then
      update pintart_private.portal_changes set status='Recusado',decided_at=now(),decided_by=uid where id=r.id;
      return jsonb_build_object('status','Recusado','kind',r.kind);
    end if;
    if coalesce(args->>'decision','')<>'approve' then raise exception 'Decisão inválida.' using errcode='22023'; end if;
    if args->>'version' is null or (args->>'version')::integer<>v then raise exception 'Painel desatualizado. Recarregue.' using errcode='40001'; end if;
    select * into a from pintart_core.appointments where id=r.appointment_id and client_id=r.client_id;
    if a.id is null or a.status not in ('Pendente','Confirmado') or a.appointment_date<>r.old_date or a.start_time<>r.old_time
       or a.appointment_date+a.start_time<=now() at time zone 'America/Sao_Paulo' then raise exception 'Atendimento alterado, encerrado ou iniciado. Recuse este pedido.' using errcode='22023'; end if;
    if not pintart_private.portal_owner_ok(r.client_id,r.owner_uid) then raise exception 'Conta da cliente não está mais autorizada.' using errcode='22023'; end if;
    if r.kind='cancel' then
      if pintart_private.net_pix_advance(p,a.id)>0 then raise exception 'Registre o estorno integral do sinal no atendimento antes de aprovar.' using errcode='22023'; end if;
      select j into ap from jsonb_array_elements(p->'appointments') j where j->>'id'=a.id;
      if pintart_private.cashback_discount(ap)>0 then
        p:=jsonb_set(p,'{clients}',(select jsonb_agg(case when j->>'id'=a.client_id then j||jsonb_build_object('cashback',round((j->>'cashback')::numeric+pintart_private.cashback_discount(ap),2)) else j end order by ord) from jsonb_array_elements(p->'clients') with ordinality as items(j,ord)));
      end if;
      p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=a.id then j||'{"status":"Cancelado"}'::jsonb else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality as q(j,ord)));
    else
      q:=pintart_private.portal_quote(p,r.client_id,a.service_id,r.new_date);
      if (q->>'price')::numeric<>a.price or (q->>'duration')::integer<>a.duration_minutes or a.repair_count<>0
        or not coalesce(pintart_private.portal_change_slot(p,a.id,r.new_date,r.new_time,a.duration_minutes),false)
      then raise exception 'Novo horário, valor ou duração não é mais compatível. Recuse e trate manualmente.' using errcode='22023'; end if;
      p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=a.id then j||jsonb_build_object('date',r.new_date,'time',to_char(r.new_time,'HH24:MI')) else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality as items(j,ord)));
    end if;
    -- This record authorizes only this exact mutation at this exact version; rollback is atomic.
    update pintart_private.portal_changes set status='Aprovado',decided_at=now(),decided_by=uid,applied_version=v+1 where id=r.id;
    update public.pintart_state set payload=p,version=v+1 where id=1 and version=v;
    if not found then raise exception 'Painel desatualizado.' using errcode='40001'; end if;
    return jsonb_build_object('status','Aprovado','kind',r.kind,'appointment_id',a.id);
  end if;

  -- Every customer action below uses the linked customer's own current appointment.
  select * into a from pintart_core.appointments where id=args->>'appointment_id' and client_id=cid;
  if a.id is null or a.status not in ('Pendente','Confirmado') or a.appointment_date+a.start_time<=now() at time zone 'America/Sao_Paulo'
    then raise exception 'Atendimento não disponível para esta operação.' using errcode='22023'; end if;
  select j into ap from jsonb_array_elements(p->'appointments') j where j->>'id'=a.id;
  if action='pix_details' then
    if not pintart_private.portal_pix_config(p)
      or exists(select 1 from jsonb_array_elements(p->'ledger') l where l->>'pixAdvanceFor'=a.id)
      or exists(select 1 from pintart_private.portal_changes c where c.appointment_id=a.id and c.status='Solicitado' and c.kind='cancel')
    then raise exception 'Pix indisponível. Consulte o estúdio.' using errcode='22023'; end if;
    required:=coalesce((ap->>'portalSignalRequired')::numeric,0);
    if coalesce(args->>'kind','signal') not in ('full','signal') then raise exception 'Tipo de Pix inválido.' using errcode='22023';end if;
    amount:=case when args->>'kind'='full' then a.price-pintart_private.cashback_discount(ap) when required>0 then required else round((a.price-pintart_private.cashback_discount(ap))*(p#>>'{settings,signal}')::numeric/100,2) end;
    if amount<=0 or amount>a.price-pintart_private.cashback_discount(ap) then raise exception 'Valor do sinal indisponível. Consulte o estúdio.' using errcode='22023'; end if;
    return jsonb_build_object('amount',amount,'pixKey',p#>>'{settings,pix}','name',p#>>'{settings,pixName}','city',p#>>'{settings,pixCity}','required',required>0,'kind',coalesce(args->>'kind','signal'));
  end if;
  if exists(select 1 from pintart_private.portal_changes c where c.appointment_id=a.id and c.status='Solicitado')
    then raise exception 'Já existe uma solicitação de alteração pendente.' using errcode='22023'; end if;
  k:=case when action='change_slots' then 'reschedule' else args->>'kind' end;
  if coalesce(k,'') not in ('cancel','reschedule') then raise exception 'Operação inválida.' using errcode='22023'; end if;
  if k='reschedule' then
    d:=(args->>'date')::date;
    q:=pintart_private.portal_quote(p,cid,a.service_id,d);
    if (q->>'price')::numeric<>a.price or (q->>'duration')::integer<>a.duration_minutes or a.repair_count<>0
      then raise exception 'Esta alteração exige revisão de preço ou duração. Consulte o estúdio.' using errcode='22023'; end if;
    if action='change_slots' then
      select coalesce(jsonb_agg(to_char(x,'HH24:MI') order by x),'[]'::jsonb) into out_rows
      from pintart_private.work_slot_starts(p,d,a.duration_minutes) x
      where pintart_private.portal_change_slot(p,a.id,d,x::time,a.duration_minutes)
       and (d<>a.appointment_date or x::time<>a.start_time);
      return jsonb_build_object('slots',out_rows,'price',a.price,'duration',a.duration_minutes);
    end if;
    if coalesce(args->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário inválido.' using errcode='22023'; end if;
    t:=(args->>'time')::time;
    if (d=a.appointment_date and t=a.start_time) or not coalesce(pintart_private.portal_change_slot(p,a.id,d,t,a.duration_minutes),false)
      then raise exception 'Novo horário indisponível.' using errcode='22023'; end if;
  end if;
  if (select count(*) from pintart_private.portal_changes c where c.client_id=cid and c.status='Solicitado')>=3
    or (select count(*) from pintart_private.portal_changes c where c.client_id=cid and c.created_at>now()-interval '24 hours')>=10
    then raise exception 'Limite de solicitações atingido. Aguarde o estúdio.' using errcode='22023'; end if;
  insert into pintart_private.portal_changes(owner_uid,client_id,appointment_id,kind,old_date,old_time,new_date,new_time)
   values(uid,cid,a.id,k,a.appointment_date,a.start_time,d,t) returning * into r;
  return jsonb_build_object('id',r.id,'status',r.status,'kind',r.kind);
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_loyalty_wait(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=(select auth.uid()); cid text; p jsonb; v integer; base jsonb; rows jsonb; rows2 jsonb;
 w pintart_private.portal_waitlist%rowtype; cr pintart_private.cashback_requests%rowtype;
 a pintart_core.appointments%rowtype; ap jsonb; q jsonb; d date; sid text; period text; wanted time; amt numeric; cap numeric;
 wanted_times text[]; options text[]; candidates text[]; choice text; op text; days date[]; day_choice date; ref text; memo text; primary_date date; 
 admin_action boolean:=action in ('admin_list','admin_decide','admin_waitlist','admin_wait_refresh');
 today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 if action not in ('catalog','mine','wait_join','wait_accept','wait_withdraw','cashback_request','cashback_withdraw','admin_list','admin_decide','admin_waitlist','admin_wait_refresh') then
   return pintart_private.portal_workflow(action,args);
 end if;
 if uid is null then raise exception 'Entre na sua conta.' using errcode='42501'; end if;
 if admin_action then
   if not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2'
     then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501'; end if;
 else
   cid:=pintart_private.portal_identity();
   if cid is null then raise exception 'Conta não vinculada a uma cliente autorizada.' using errcode='42501'; end if;
 end if;
 if action in ('wait_join','wait_accept','wait_withdraw','cashback_request','cashback_withdraw','admin_decide','admin_wait_refresh','admin_waitlist') then
   perform 1 from pintart_private.state_head where id=1 for update;
    select payload,version into strict p,v from public.pintart_state where id=1;
 else
   perform 1 from pintart_private.state_head where id=1 for share;
    select payload,version into strict p,v from public.pintart_state where id=1;
 end if;
 if not admin_action then
   cid:=pintart_private.portal_identity();
   if cid is null then raise exception 'Conta não vinculada a uma cliente autorizada.' using errcode='42501'; end if;
 end if;
 if action='catalog' then
   return pintart_private.portal_workflow(action,args)||jsonb_build_object('wait_open',pintart_private.wait_enabled(p));
 elsif action='mine' then
   base:=pintart_private.portal_workflow(action,args);
   select coalesce(jsonb_agg(x||jsonb_build_object(
     'cashback_discount',pintart_private.cashback_discount(j),
     'cashback_max',case when p#>'{settings,loyalty}'='true'::jsonb and p#>'{settings,portalCashback}'='true'::jsonb
       and x->>'status' in ('Pendente','Confirmado') and (x->>'date')::date+(x->>'time')::time>now() at time zone 'America/Sao_Paulo'
       and not exists(select 1 from pintart_private.cashback_requests c where c.appointment_id=x->>'id' and c.status in ('Solicitado','Aprovado'))
       and not exists(select 1 from pintart_private.portal_changes c where c.appointment_id=x->>'id' and c.status='Solicitado' and c.kind='cancel')
       then pintart_private.cashback_cap(p,j,cid) else 0 end,
     'can_pix',coalesce((x->>'can_pix')::boolean,false) and (x->>'price')::numeric>pintart_private.cashback_discount(j)
   ) order by ord),'[]'::jsonb) into rows
   from jsonb_array_elements(base->'appointments') with ordinality as items(x,ord)
   join lateral (select a0 j from jsonb_array_elements(p->'appointments') a0 where a0->>'id'=x->>'id') z on true;
   base:=jsonb_set(base,'{appointments}',rows);
   select coalesce(jsonb_agg(x order by x->>'created_at' desc),'[]'::jsonb) into rows from (
     select jsonb_build_object('id',w0.id,'service',coalesce(s.name,'Serviço indisponível'),'date',w0.desired_date,'desired_dates',to_jsonb(case when cardinality(w0.desired_dates)>0 then w0.desired_dates else array[w0.desired_date] end),'note',w0.note,'offer_date',coalesce(w0.offer_date,w0.desired_date),'period',w0.period,'desired_time',to_char(w0.desired_time,'HH24:MI'),
       'status',case when w0.status='Ofertada' and (w0.expires_at<=now() or not pintart_private.wait_enabled(p)) then 'Expirada' else w0.status end,
       'addons',w0.addons,'desired_times',to_jsonb(w0.desired_times),'offer_times',to_jsonb(w0.offer_times),'manual',w0.offered_by is not null,'request_id',w0.request_id,'offer_time',to_char(w0.offer_time,'HH24:MI'),'offer_price',w0.offer_price,'expires_at',w0.expires_at,'created_at',w0.created_at) x
     from pintart_private.portal_waitlist w0 left join pintart_core.services s on s.id=w0.service_id
     where w0.client_id=cid order by w0.created_at desc limit 100
   ) z;
   select coalesce(jsonb_agg(x order by x->>'created_at' desc),'[]'::jsonb) into rows2 from (
     select jsonb_build_object('id',c.id,'appointment_id',c.appointment_id,'service',s.name,'date',a0.appointment_date,
       'amount',c.amount,'status',case when c.status='Aprovado' and a0.status='Concluído' then 'Resgatado'
         when c.status='Aprovado' and a0.status in ('Cancelado','No show') then 'Restituído' else c.status end,'created_at',c.created_at) x
     from pintart_private.cashback_requests c join pintart_core.appointments a0 on a0.id=c.appointment_id
       join pintart_core.services s on s.id=a0.service_id
     where c.client_id=cid and a0.client_id=cid order by c.created_at desc limit 100
   ) z;
   return base||jsonb_build_object('waitlist',rows,'cashback_requests',rows2);
 elsif action in ('admin_waitlist','admin_wait_refresh') then
   perform pintart_private.refresh_waitlist();
   op:=coalesce(args->>'operation','list');
   if op not in ('list','options','offer','decline') then raise exception 'Operação inválida.' using errcode='22023';end if;
   if op<>'list' then
     select * into w from pintart_private.portal_waitlist where id=(args->>'id')::uuid and status in ('Aguardando','Ofertada') for update;
     if not found then raise exception 'Inscrição indisponível. Atualize a fila.' using errcode='22023';end if;
     if op='decline' then
       update pintart_private.portal_waitlist set status='Retirada' where id=w.id;
       perform pintart_private.refresh_waitlist();
       return jsonb_build_object('status','Retirada');
     end if;
     if not pintart_private.wait_enabled(p) then raise exception 'Lista de espera fechada.' using errcode='22023';end if;
     if not pintart_private.portal_owner_ok(w.client_id,w.owner_uid) then raise exception 'Cadastro da cliente indisponível.' using errcode='22023';end if;
     d:=coalesce(nullif(args->>'date','')::date,w.offer_date,w.desired_date);
     q:=pintart_private.portal_quote_addons(p,w.client_id,w.service_id,d,w.addons);
     -- Explicit alternative offers can differ from the customer's preference.
     w.desired_date:=d; w.desired_time:=null; w.desired_times:='{}';w.period:='any';
     candidates:=pintart_private.manual_wait_candidates(p,w,(q->>'duration')::integer);
     if op='options' then return jsonb_build_object('times',to_jsonb(candidates),'duration',q->'duration','price',q->'price');end if;
     options:=pintart_private.wait_time_array(args->'times');
     if cardinality(options)<1 or not options <@ candidates then raise exception 'Selecione apenas horários disponíveis. Atualize as opções.' using errcode='22023';end if;
     -- Master-approved proposals apply only to these named times, price and duration.
     update pintart_private.portal_waitlist set status='Ofertada',offer_date=d,offer_times=options,offer_time=options[1]::time,
       offer_duration=(q->>'duration')::int,offer_price=(q->>'price')::numeric,offered_by=uid,
       expires_at=least(now()+make_interval(mins=>least(1440,greatest(5,coalesce((p#>>'{settings,waitMinutes}')::integer,45)))),
         (w.desired_date+options[1]::time) at time zone 'America/Sao_Paulo') where id=w.id;
     return jsonb_build_object('status','Ofertada');
   end if;
   select coalesce(jsonb_agg(x order by x->>'created_at'),'[]'::jsonb) into rows from (
     select jsonb_build_object('id',w0.id,'client',coalesce(c.name,'Cadastro indisponível'),'service',coalesce(s.name,'Serviço indisponível'),
       'date',w0.desired_date,'desired_dates',to_jsonb(case when cardinality(w0.desired_dates)>0 then w0.desired_dates else array[w0.desired_date] end),'note',w0.note,'offer_date',coalesce(w0.offer_date,w0.desired_date),'period',w0.period,'desired_time',to_char(w0.desired_time,'HH24:MI'),'status',w0.status,
       'segment',case when pintart_private.client_recurring(w0.client_id,today+1) then 'recurring' else 'new' end,'offer_time',to_char(w0.offer_time,'HH24:MI'),
       'addons',w0.addons,'desired_times',to_jsonb(w0.desired_times),'offer_times',to_jsonb(w0.offer_times),'manual',w0.offered_by is not null,'request_id',w0.request_id,
       'expires_at',w0.expires_at,'created_at',w0.created_at) x
     from pintart_private.portal_waitlist w0 left join pintart_core.clients c on c.id=w0.client_id
       left join pintart_core.services s on s.id=w0.service_id
     where w0.status in ('Aguardando','Ofertada') or w0.created_at>now()-interval '30 days' order by case when w0.status in ('Aguardando','Ofertada') then 0 else 1 end,w0.created_at desc limit 300
   ) z;
   return jsonb_build_object('waitlist',rows);
 elsif action='admin_list' then
   base:=pintart_private.portal_workflow(action,args);
   select coalesce(jsonb_agg(x order by x->>'created_at'),'[]'::jsonb) into rows from (
     select jsonb_build_object('id',c.id,'kind','cashback','client',cl.name,'service',s.name,'date',a0.appointment_date,
       'time',to_char(a0.start_time,'HH24:MI'),'duration',a0.duration_minutes,'price',a0.price,'amount',c.amount,
       'status',c.status,'appointment_id',a0.id,'created_at',c.created_at) x
     from pintart_private.cashback_requests c join pintart_core.appointments a0 on a0.id=c.appointment_id
     join pintart_core.clients cl on cl.id=a0.client_id join pintart_core.services s on s.id=a0.service_id
     where c.status='Solicitado' order by c.created_at limit 100
   ) z;
   return rows||base;
 elsif action='admin_decide' then
   select * into cr from pintart_private.cashback_requests where id=(args->>'id')::uuid for update;
   if not found then return pintart_private.portal_workflow(action,args); end if;
   if cr.status<>'Solicitado' then raise exception 'Solicitação já finalizada.' using errcode='22023'; end if;
   if args->>'decision'='reject' then
     update pintart_private.cashback_requests set status='Recusado',decided_at=now(),decided_by=uid where id=cr.id;
     return jsonb_build_object('status','Recusado','kind','cashback');
   end if;
   if coalesce(args->>'decision','')<>'approve' then raise exception 'Decisão inválida.' using errcode='22023'; end if;
   if args->>'version' is null or (args->>'version')::integer<>v then raise exception 'Painel desatualizado. Recarregue.' using errcode='40001'; end if;
   if not coalesce(p#>'{settings,loyalty}'='true'::jsonb,false) or not coalesce(p#>'{settings,portalCashback}'='true'::jsonb,false)
     then raise exception 'Resgate de cashback desativado.' using errcode='22023'; end if;
   if not pintart_private.portal_owner_ok(cr.client_id,cr.owner_uid) then raise exception 'Conta da cliente não está mais autorizada.' using errcode='22023'; end if;
   select * into a from pintart_core.appointments where id=cr.appointment_id and client_id=cr.client_id;
   select j into ap from jsonb_array_elements(p->'appointments') j where j->>'id'=a.id;
   if a.id is null or a.status not in ('Pendente','Confirmado') or a.appointment_date+a.start_time<=now() at time zone 'America/Sao_Paulo'
     or ap ? 'cashbackDiscount' or cr.amount>pintart_private.cashback_cap(p,ap,cr.client_id)
     or exists(select 1 from pintart_private.portal_changes c where c.appointment_id=a.id and c.status='Solicitado' and c.kind='cancel')
     then raise exception 'Saldo, sinal ou atendimento mudou. Recuse o resgate e solicite novamente.' using errcode='22023'; end if;
   p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=a.id then j||jsonb_build_object('cashbackDiscount',cr.amount) else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality as items(j,ord)));
   p:=jsonb_set(p,'{clients}',(select jsonb_agg(case when j->>'id'=cr.client_id then j||jsonb_build_object('cashback',round((j->>'cashback')::numeric-cr.amount,2)) else j end order by ord) from jsonb_array_elements(p->'clients') with ordinality as items(j,ord)));
   update pintart_private.cashback_requests set status='Aprovado',decided_at=now(),decided_by=uid,applied_version=v+1 where id=cr.id;
   update public.pintart_state set payload=p,version=v+1 where id=1 and version=v;
   if not found then raise exception 'Painel desatualizado.' using errcode='40001'; end if;
   return jsonb_build_object('status','Aprovado','kind','cashback','appointment_id',a.id);
 elsif action='cashback_withdraw' then
   update pintart_private.cashback_requests set status='Retirado',decided_at=now(),decided_by=uid
     where id=(args->>'id')::uuid and client_id=cid and status='Solicitado';
   if not found then raise exception 'Solicitação indisponível.' using errcode='22023'; end if;
   return jsonb_build_object('status','Retirado');
 elsif action='cashback_request' then
   if not coalesce(p#>'{settings,loyalty}'='true'::jsonb,false) or not coalesce(p#>'{settings,portalCashback}'='true'::jsonb,false)
     then raise exception 'Resgate de cashback desativado.' using errcode='22023'; end if;
   select * into a from pintart_core.appointments where id=args->>'appointment_id' and client_id=cid;
   select j into ap from jsonb_array_elements(p->'appointments') j where j->>'id'=a.id;
   if a.id is null or a.status not in ('Pendente','Confirmado') or a.appointment_date+a.start_time<=now() at time zone 'America/Sao_Paulo'
     or ap ? 'cashbackDiscount' or exists(select 1 from pintart_private.cashback_requests c where c.appointment_id=a.id and c.status in ('Solicitado','Aprovado'))
     or exists(select 1 from pintart_private.portal_changes c where c.appointment_id=a.id and c.status='Solicitado' and c.kind='cancel')
     then raise exception 'Atendimento indisponível para resgate.' using errcode='22023'; end if;
   if coalesce(args->>'amount','') !~ '^[0-9]+(\.[0-9]{1,2})?$' then raise exception 'Valor de cashback inválido.' using errcode='22023'; end if;
   amt:=(args->>'amount')::numeric; cap:=pintart_private.cashback_cap(p,ap,cid);
   if amt<=0 or amt>cap then raise exception 'Valor excede o cashback disponível ou o saldo do atendimento.' using errcode='22023'; end if;
   if (select count(*) from pintart_private.cashback_requests where client_id=cid and status='Solicitado')>=3
     or (select count(*) from pintart_private.cashback_requests where client_id=cid and created_at>now()-interval '24 hours')>=10
     then raise exception 'Limite de solicitações atingido.' using errcode='22023'; end if;
   insert into pintart_private.cashback_requests(owner_uid,client_id,appointment_id,amount) values(uid,cid,a.id,amt) returning * into cr;
   return jsonb_build_object('id',cr.id,'status',cr.status);
 elsif action='wait_withdraw' then
   update pintart_private.portal_waitlist set status='Retirada' where id=(args->>'id')::uuid and client_id=cid and status in ('Aguardando','Ofertada');
   if not found then raise exception 'Inscrição indisponível.' using errcode='22023'; end if;
   perform pintart_private.refresh_waitlist();
   return jsonb_build_object('status','Retirada');
 elsif action='wait_join' then
   if not pintart_private.wait_enabled(p) then raise exception 'Lista de espera fechada.' using errcode='22023'; end if;
   sid:=args->>'service_id'; d:=(args->>'date')::date; period:=args->>'period';
   if coalesce(period,'') not in ('morning','afternoon','any') then raise exception 'Período inválido.' using errcode='22023'; end if;
   primary_date:=d;
   memo:=trim(coalesce(args->>'note',''));if length(memo)>500 then raise exception 'Observação de até 500 caracteres.' using errcode='22023';end if;
   ref:=nullif(args->>'inspiration_id','');
   if ref is not null and pintart_private.portal_inspiration(sid,ref,cid) is null then raise exception 'Inspiração indisponível para este serviço.' using errcode='22023';end if;
   if args ? 'desired_dates' then
     if jsonb_typeof(args->'desired_dates') is distinct from 'array' or jsonb_array_length(args->'desired_dates')>6 then raise exception 'Selecione até seis datas.' using errcode='22023';end if;
     if exists(select 1 from jsonb_array_elements_text(args->'desired_dates') x where x is null or x !~ '^\d{4}-\d{2}-\d{2}$') then raise exception 'Data inválida.' using errcode='22023';end if;
     select array_agg(distinct dd order by dd) into days from (select primary_date dd union all select x::date from jsonb_array_elements_text(args->'desired_dates') x) z;
   else days:=array[primary_date];end if;
   if cardinality(days)>6 then raise exception 'Selecione até seis datas.' using errcode='22023';end if;
   foreach day_choice in array days loop
     d:=day_choice;
     q:=pintart_private.portal_quote_addons(p,cid,sid,d,args->'addons');
   wanted_times:=pintart_private.wait_time_array(coalesce(args->'desired_times','[]'::jsonb));
   if cardinality(wanted_times)>0 and period<>'any' then raise exception 'Selecione horários específicos ou um período.' using errcode='22023';end if;
   if cardinality(wanted_times)>0 and nullif(args->>'desired_time','') is not null then raise exception 'Escolha um formato de horário.' using errcode='22023';end if;
   foreach choice in array wanted_times loop
     if d+choice::time<=now() at time zone 'America/Sao_Paulo' or not pintart_private.slot_fits_work_period(p,d,choice::time,(q->>'duration')::int,true)
     then raise exception 'Escolha horários futuros dentro do expediente, em intervalos de 30 minutos.' using errcode='22023';end if;
   end loop;
   if nullif(args->>'desired_time','') is not null then
    if period<>'any' or (args->>'desired_time')!~'^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário desejado inválido.' using errcode='22023';end if;
    wanted:=(args->>'desired_time')::time;
    if d+wanted<=now() at time zone 'America/Sao_Paulo' or not pintart_private.slot_fits_work_period(p,d,wanted,(q->>'duration')::int,true) then raise exception 'Escolha um horário futuro de atendimento, em intervalos de 30 minutos.' using errcode='22023';end if;
   end if;
   end loop;
   d:=primary_date;
   q:=pintart_private.portal_quote_addons(p,cid,sid,d,args->'addons');
   w.client_id:=cid;w.desired_date:=d;w.desired_times:=wanted_times;w.desired_time:=wanted;w.period:=period;
   if pintart_private.priority_allows_new(p,cid,d) and cardinality(pintart_private.manual_wait_candidates(p,w,(q->>'duration')::int))>0 then
    raise exception 'Ainda há horário disponível nesta data. Agende diretamente na agenda.' using errcode='22023';
   end if;
   if (select count(*) from pintart_private.portal_waitlist where status in ('Aguardando','Ofertada'))>=200
     or (select count(*) from pintart_private.portal_waitlist where client_id=cid and status in ('Aguardando','Ofertada'))>=3
     or (select count(*) from pintart_private.portal_waitlist where client_id=cid and created_at>now()-interval '24 hours')>=10
     then raise exception 'Limite de inscrições atingido. Aguarde as ofertas.' using errcode='22023'; end if;
   perform pintart_private.refresh_waitlist();
   select * into w from pintart_private.portal_waitlist where client_id=cid and service_id=sid and desired_date=d and status in ('Aguardando','Ofertada') for update;
   if found then
     if w.status='Ofertada' then raise exception 'Já existe uma oferta para esta data. Responda ou retire a inscrição.' using errcode='22023';end if;
     update pintart_private.portal_waitlist set period=args->>'period',desired_time=wanted,desired_times=wanted_times,desired_dates=days,note=memo,inspiration_id=ref,addons=coalesce((select jsonb_agg(jsonb_build_object('id',j->>'id','qty',j->'qty') order by j->>'id') from jsonb_array_elements(coalesce(args->'addons','[]'::jsonb)) j),'[]'::jsonb),reminder_text=pintart_private.portal_reminder(p,sid,args->'reminder_ack') where id=w.id;
   else
     insert into pintart_private.portal_waitlist(owner_uid,client_id,service_id,desired_date,period,desired_time,desired_times,desired_dates,note,inspiration_id,addons,reminder_text) values(uid,cid,sid,d,period,wanted,wanted_times,days,memo,ref,coalesce((select jsonb_agg(jsonb_build_object('id',j->>'id','qty',j->'qty') order by j->>'id') from jsonb_array_elements(coalesce(args->'addons','[]'::jsonb)) j),'[]'::jsonb),pintart_private.portal_reminder(p,sid,args->'reminder_ack')) returning * into w;
   end if;
   perform pintart_private.refresh_waitlist();
   select * into w from pintart_private.portal_waitlist where id=w.id;
   return jsonb_build_object('id',w.id,'status',w.status);
 elsif action='wait_accept' then
   if not pintart_private.wait_enabled(p) then raise exception 'Lista de espera fechada.' using errcode='22023'; end if;
   select * into w from pintart_private.portal_waitlist where id=(args->>'id')::uuid and client_id=cid for update;
   if w.id is null or w.status<>'Ofertada' or w.expires_at<=now() then raise exception 'Oferta indisponível ou expirada.' using errcode='22023'; end if;
   d:=coalesce(w.offer_date,w.desired_date);
   if (args ? 'offer_date' and (args->>'offer_date')::date is distinct from d) or (not(args ? 'offer_date') and d<>w.desired_date)
   then raise exception 'A data da oferta mudou. Atualize a lista antes de confirmar.' using errcode='22023';end if;
   q:=pintart_private.portal_quote_addons(p,cid,w.service_id,d,w.addons);
   w.desired_date:=d;
   choice:=coalesce(nullif(args->>'time',''),to_char(w.offer_time,'HH24:MI'));
   if choice is null or choice !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or not choice=any(case when cardinality(w.offer_times)>0 then w.offer_times else array[to_char(w.offer_time,'HH24:MI')] end) then raise exception 'Escolha um horário oferecido.' using errcode='22023';end if;
   if w.offered_by is not null then
     if not exists(select 1 from pintart_private.admins where user_id=w.offered_by) then raise exception 'Oferta precisa de nova avaliação.' using errcode='22023';end if;
     w.desired_time:=null;w.desired_times:='{}';w.period:='any';
     if not choice=any(pintart_private.manual_wait_candidates(p,w,(q->>'duration')::int)) then raise exception 'Este horário não está mais disponível. Solicite nova oferta.' using errcode='22023';end if;
   end if;
   w.offer_time:=choice::time;
   if (q->>'price')::numeric<>w.offer_price or (q->>'duration')::integer<>w.offer_duration
     or not coalesce(pintart_private.portal_slot_available(p,w.desired_date,w.offer_time,w.offer_duration),false)
     or exists(select 1 from pintart_private.portal_requests r where r.status='Solicitado' and r.appointment_date=w.desired_date
       and tsrange(r.appointment_date+r.start_time,r.appointment_date+r.start_time+r.duration_minutes*interval '1 minute','[)')
        && tsrange(w.desired_date+w.offer_time,w.desired_date+w.offer_time+w.offer_duration*interval '1 minute','[)'))
     then raise exception 'Vaga ou preço mudou. Atualize a lista de espera.' using errcode='22023'; end if;
   if coalesce(args->>'confirmed_price','') !~ '^[0-9]+([.][0-9]{1,2})?$' then raise exception 'Confirme o valor exibido na oferta.' using errcode='22023';end if;
   if (args->>'confirmed_price')::numeric is distinct from w.offer_price then raise exception 'O valor da oferta mudou. Atualize a lista antes de confirmar.' using errcode='22023';end if;
   -- Recheck price acknowledgment; this uses the normal customer gate for scheduled price changes.
   if pintart_private.portal_price_item(w.service_id,w.desired_date) is not null and not exists(
     select 1 from pintart_private.portal_acknowledgments ack where ack.client_id=cid and ack.kind='price'
       and ack.subject_id=pintart_private.portal_price_item(w.service_id,w.desired_date)->>'id'
       and ack.version=pintart_private.portal_price_item(w.service_id,w.desired_date)->>'version') then
     if args->>'price_ack' is distinct from (pintart_private.portal_price_item(w.service_id,w.desired_date)->>'version') then
       -- Explicit acceptance of the displayed exact price is required in the updated portal.
       if coalesce(args->>'confirmed_price','') !~ '^[0-9]+([.][0-9]{1,2})?$' or (args->>'confirmed_price')::numeric is distinct from w.offer_price then raise exception 'Confirme o valor exibido na oferta.' using errcode='22023';end if;
     end if;
     insert into pintart_private.portal_acknowledgments(client_id,kind,subject_id,version,content)
     values(cid,'price',pintart_private.portal_price_item(w.service_id,w.desired_date)->>'id',pintart_private.portal_price_item(w.service_id,w.desired_date)->>'version',pintart_private.portal_price_item(w.service_id,w.desired_date))
     on conflict(client_id,kind,subject_id,version) do nothing;
   end if;
   update pintart_private.portal_waitlist set offer_time=w.offer_time where id=w.id;
   base:=pintart_private.portal_dispatch('request',jsonb_build_object('service_id',w.service_id,'date',w.desired_date,'time',to_char(w.offer_time,'HH24:MI'),'price',w.offer_price,'duration',w.offer_duration,'addons',w.addons,'reminder_ack',w.reminder_text=coalesce(pintart_private.service_item(p,w.service_id)->>'addonReminder',''),'inspiration_id',case when pintart_private.portal_inspiration(w.service_id,w.inspiration_id,cid) is not null then w.inspiration_id else null end));
   update pintart_private.portal_waitlist set status='Aceita',request_id=(base->>'id')::uuid where id=w.id;
   return jsonb_build_object('status','Aceita','request_id',base->>'id','confirmed',coalesce((base->>'confirmed')::boolean,false),'awaiting_signal',coalesce((base->>'awaiting_signal')::boolean,false));
 end if;
 raise exception 'Operação inválida.' using errcode='22023';
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.validate_schedule_extensions(p jsonb, prior jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare cfg jsonb:=p->'settings'; wh jsonb:=cfg->'weeklyHours'; b jsonb; h jsonb; a jsonb; ix integer; old_a jsonb; start_at time; end_at time;
begin
 if cfg ? 'agendaExceptions' then
  if jsonb_typeof(cfg->'agendaExceptions') is distinct from 'array' or jsonb_array_length(cfg->'agendaExceptions')>1000 then raise exception 'Exceções de agenda inválidas.' using errcode='23514';end if;
  for h in select value from jsonb_array_elements(cfg->'agendaExceptions') loop
   if jsonb_typeof(h) is distinct from 'object' or not coalesce(pintart_private.valid_date(h->>'date'),false)
    or jsonb_typeof(h->'enabled') is distinct from 'boolean' or coalesce(h->>'start','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    or coalesce(h->>'end','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or h->>'start'>=h->>'end' or not pintart_private.valid_work_periods(h) then raise exception 'Horário excepcional inválido.' using errcode='23514';end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(cfg->'agendaExceptions') x group by x->>'date' having count(*)>1) then raise exception 'Data excepcional duplicada.' using errcode='23514';end if;
 end if;
 if cfg ? 'portalTermTopics' then
  if jsonb_typeof(cfg->'portalTermTopics') is distinct from 'array' or jsonb_array_length(cfg->'portalTermTopics')>20 then raise exception 'Limite de 20 tópicos do termo.' using errcode='23514';end if;
  if exists(select 1 from jsonb_array_elements(cfg->'portalTermTopics') x where jsonb_typeof(x)<>'string' or length(trim(x#>>'{}')) not between 3 and 1000) then raise exception 'Tópico do termo inválido.' using errcode='23514';end if;
 end if;
 if cfg ? 'weeklyHours' then
  if jsonb_typeof(wh) is distinct from 'object' or (select count(*) from jsonb_object_keys(wh))<>7 then raise exception 'Configure os sete dias da semana.' using errcode='23514';end if;
  for ix in 0..6 loop
   h:=wh->(ix::text);
   if jsonb_typeof(h) is distinct from 'object' or jsonb_typeof(h->'enabled') is distinct from 'boolean'
    or coalesce(h->>'start','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or coalesce(h->>'end','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    or h->>'start'>=h->>'end' or not pintart_private.valid_work_periods(h) then raise exception 'Horário semanal inválido.' using errcode='23514';end if;
  end loop;
  -- Only enforce new/moved reservations; changing opening hours preserves
  -- already reserved visits and their audit/history.
  for a in select value from jsonb_array_elements(p->'appointments') where value->>'status' in ('Pendente','Confirmado') loop
   select value into old_a from jsonb_array_elements(prior->'appointments') where value->>'id'=a->>'id';
   if old_a is not null and old_a->>'status' in ('Pendente','Confirmado') and (a->>'date',a->>'time',a->>'duration') is not distinct from (old_a->>'date',old_a->>'time',old_a->>'duration') then continue;end if;
   if not pintart_private.slot_fits_work_period(p,(a->>'date')::date,(a->>'time')::time,(a->>'duration')::int,false) then
    raise exception 'Agendamento fora do horário personalizado do dia.' using errcode='23514';end if;
  end loop;
 end if;
 -- A date-specific override is enforced even for a legacy weekly schedule.
 if cfg ? 'agendaExceptions' and not (cfg ? 'weeklyHours') then
  for a in select ap.value from jsonb_array_elements(p->'appointments') ap(value) where ap.value->>'status' in ('Pendente','Confirmado') and exists(select 1 from jsonb_array_elements(cfg->'agendaExceptions') x where x->>'date'=ap.value->>'date') loop
   select value into old_a from jsonb_array_elements(prior->'appointments') where value->>'id'=a->>'id';
   if old_a is not null and old_a->>'status' in ('Pendente','Confirmado') and (a->>'date',a->>'time',a->>'duration') is not distinct from (old_a->>'date',old_a->>'time',old_a->>'duration') then continue;end if;
   if not pintart_private.slot_fits_work_period(p,(a->>'date')::date,(a->>'time')::time,(a->>'duration')::int,false) then raise exception 'Agendamento fora do horário excepcional.' using errcode='23514';end if;
  end loop;
 end if;
 if cfg ? 'agendaBlocks' and (jsonb_typeof(cfg->'agendaBlocks') is distinct from 'array' or jsonb_array_length(cfg->'agendaBlocks')>3000) then raise exception 'Bloqueios pessoais inválidos.' using errcode='23514';end if;
 for b in select value from jsonb_array_elements(coalesce(cfg->'agendaBlocks','[]'::jsonb)) loop
  if jsonb_typeof(b) is distinct from 'object' or coalesce(b->>'id','') !~ '^[a-zA-Z0-9_-]{1,128}$' or not coalesce(pintart_private.valid_date(b->>'date'),false)
   or length(trim(coalesce(b->>'title',''))) not between 1 and 150 or length(coalesce(b->>'notes',''))>500
   or coalesce(b->>'start','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or coalesce(b->>'end','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or b->>'start'>=b->>'end' then raise exception 'Compromisso pessoal inválido.' using errcode='23514';end if;
 end loop;
 if exists(select 1 from jsonb_array_elements(coalesce(cfg->'agendaBlocks','[]'::jsonb)) x group by x->>'id' having count(*)>1) then raise exception 'Bloqueio duplicado.' using errcode='23514';end if;
 if exists(select 1 from jsonb_array_elements(coalesce(cfg->'agendaBlocks','[]'::jsonb)) bb join jsonb_array_elements(coalesce(cfg->'agendaBlocks','[]'::jsonb)) cc
  on bb->>'id'<cc->>'id' and bb->>'date'=cc->>'date' and bb->>'start'<cc->>'end' and bb->>'end'>cc->>'start') then raise exception 'Conflito entre bloqueios pessoais.' using errcode='23514';end if;
 if exists(select 1 from jsonb_array_elements(p->'appointments') aa where aa->>'status' in ('Pendente','Confirmado','Concluído')
  and pintart_private.slot_is_blocked(p,(aa->>'date')::date,(aa->>'time')::time,(aa->>'duration')::int)) then raise exception 'Compromisso pessoal conflita com atendimento reservado.' using errcode='23514';end if;
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.admin_addon_adjustment_ok(p jsonb, old_a jsonb, new_a jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare old_lines jsonb:=coalesce(old_a->'addons','[]'::jsonb); new_lines jsonb:=coalesce(new_a->'addons','[]'::jsonb); canonical jsonb; old_price numeric; old_duration integer; new_price numeric; new_duration integer; received numeric:=0;
begin
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then return false;end if;
 if old_a->>'status' not in ('Pendente','Confirmado') or new_a->>'status' is distinct from old_a->>'status'
  or (old_a-array['addons','price','duration']) is distinct from (new_a-array['addons','price','duration'])
  or old_lines=new_lines then return false;end if;
 canonical:=pintart_private.booking_addon_lines(p,new_a->>'service',(new_a->>'date')::date,new_lines);
 if canonical is distinct from new_lines then return false;end if;
 select coalesce(sum((x->>'qty')::int*(x->>'unitPrice')::numeric),0),coalesce(sum((x->>'qty')::int*(x->>'unitDuration')::int),0) into old_price,old_duration from jsonb_array_elements(old_lines) x;
 select coalesce(sum((x->>'qty')::int*(x->>'unitPrice')::numeric),0),coalesce(sum((x->>'qty')::int*(x->>'unitDuration')::int),0) into new_price,new_duration from jsonb_array_elements(new_lines) x;
 if (new_a->>'price')::numeric is distinct from round((old_a->>'price')::numeric-old_price+new_price,2)
 or (new_a->>'duration')::int is distinct from (old_a->>'duration')::int-old_duration+new_duration then return false;end if;
 received:=coalesce((pintart_private.net_pix_lookup(p)->>(old_a->>'id'))::numeric,0);
 if (new_a->>'price')::numeric < greatest(received+pintart_private.cashback_discount(new_a),coalesce((new_a->>'portalSignalRequired')::numeric,0)) then return false;end if;
 if (new_a->>'duration')::int>(old_a->>'duration')::int and not pintart_private.slot_fits_work_period(p,(new_a->>'date')::date,(new_a->>'time')::time,(new_a->>'duration')::int,false) then return false;end if;
 return true;
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_content()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare cfg jsonb; content jsonb; today text:=(now() at time zone 'America/Sao_Paulo')::date::text;
begin
 if pintart_private.portal_identity() is null then raise exception 'Acesso negado.' using errcode='42501';end if;
 select coalesce(jsonb_object_agg(property,value),'{}'::jsonb) into cfg from pintart_core.document_properties where section='settings';
 content:=jsonb_build_object(
 'studio',left(coalesce(cfg->>'studio','Pintart'),150),
 'professional',left(coalesce(cfg->>'professional',''),150),
 'email',left(coalesce(cfg->>'email',''),254),
 'phone',left(coalesce(cfg->>'phone',''),30),
 'title',left(coalesce(cfg->>'portalTitle','Seu tempo, seu cuidado.'),150),
 'subtitle',left(coalesce(cfg->>'portalSubtitle','Escolha seu cuidado e acompanhe suas visitas ao estúdio.'),600),
 'about',left(coalesce(cfg->>'portalAbout',''),4000),
 'address',left(coalesce(cfg->>'portalAddress',''),600),
 'additional',left(coalesce(cfg->>'portalAdditional',''),4000),
 'days',left(coalesce(cfg->>'days',''),180),
 'start',left(coalesce(cfg->>'start',''),5),
 'end',left(coalesce(cfg->>'end',''),5),
 'weekly_hours',case when jsonb_typeof(cfg->'weeklyHours')='object' then (select jsonb_object_agg(k,jsonb_build_object('enabled',v->'enabled','start',v->>'start','end',v->>'end','periods',coalesce(v->'periods',jsonb_build_array(jsonb_build_object('start',v->>'start','end',v->>'end'))))) from jsonb_each(cfg->'weeklyHours') q(k,v) where k in ('0','1','2','3','4','5','6')) else null end,
 'pix',case when cfg->'portalShowPix' is distinct from 'false'::jsonb then left(coalesce(cfg->>'pix',''),254) else '' end,
 'pix_name',case when cfg->'portalShowPix' is distinct from 'false'::jsonb and coalesce(cfg->>'pix','')<>'' then left(coalesce(cfg->>'pixName',''),100) else '' end,
 'rules',left(coalesce(cfg->>'portalRules',''),12000),
 'logo',case when cfg->>'portalLogo' ~ '^https://[^[:space:]]+$' then left(cfg->>'portalLogo',2000) else '' end,
 'cover',case when cfg->>'portalCover' ~ '^https://[^[:space:]]+$' then left(cfg->>'portalCover',2000) else '' end,
 'notices',coalesce((select jsonb_agg(jsonb_build_object('name',left(attributes->>'name',150),'text',left(attributes->>'text',4000)) order by ordinal) from
 (select attributes,ordinal from pintart_core.flex_records where collection='notices' and attributes->'active'='true'::jsonb and attributes->'mandatory' is distinct from 'true'::jsonb
 and attributes->>'start'<=today and attributes->>'end'>=today order by ordinal limit 30) n),'[]'::jsonb),
 'requirements',pintart_private.portal_requirements(pintart_private.portal_identity()),
 'media',coalesce((select jsonb_agg(jsonb_build_object('id',row_id,'type',collection,'title',left(attributes->>'name',150),'description',left(attributes->>'desc',2000),'category',left(attributes->>'cat',60),
 'image',case when attributes->>'image' ~ '^https://[^[:space:]]+$' then left(attributes->>'image',2000) else '' end,
 'url',case when collection<>'gallery' and attributes->>'url' ~ '^https://[^[:space:]]+$' then left(attributes->>'url',2000) else '' end)
 order by collection,ordinal) from (select collection,row_id,attributes,ordinal from pintart_core.flex_records where collection in ('gallery','products','courses') and (collection<>'products' or cfg->'shop'='true'::jsonb)
 and attributes->'active'='true'::jsonb order by collection,ordinal limit 100) m),'[]'::jsonb));
 return content;
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.recurring_approve(plan_id text, expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor_id uuid:=auth.uid(); p jsonb; v integer; plan jsonb; seq jsonb; meta jsonb; r jsonb; a jsonb; aid text; new_d date; new_t time;
 ids text[]:='{}'; sid text; atnow timestamp:=now() at time zone 'America/Sao_Paulo'; start_t time; end_t time;
begin
 if actor_id is null or not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
 perform 1 from pintart_private.state_head where id=1 for update;
 select version,payload into strict v,p from public.pintart_state where id=1;
 if v is distinct from expected_version then raise exception 'Painel desatualizado. Recarregue antes de confirmar.' using errcode='40001';end if;
 select value into plan from jsonb_array_elements(coalesce(p->'recurrencePlans','[]'::jsonb)) where value->>'id'=plan_id;
 if not found then raise exception 'Proposta não encontrada.' using errcode='22023';end if;
 sid:=plan->>'sequenceId';
 select value into seq from jsonb_array_elements(coalesce(p->'recurrences','[]'::jsonb)) where value->>'id'=sid;
 if not found or coalesce(seq->>'endedAt','')<>'' then raise exception 'Sequência encerrada ou inexistente.' using errcode='22023';end if;
 start_t:=(p#>>'{settings,start}')::time; end_t:=(p#>>'{settings,end}')::time;
 for r in select value from jsonb_array_elements(plan->'moves') loop
  aid:=r->>'appointmentId';if aid is null or aid=any(ids) then raise exception 'Atendimento duplicado na proposta.' using errcode='22023';end if;
  ids:=array_append(ids,aid);
  select value into a from jsonb_array_elements(p->'appointments') where value->>'id'=aid;
  if not found or a->>'recurrenceId' is distinct from sid or a->>'status' not in ('Pendente','Confirmado') or (a->>'date')::date+(a->>'time')::time<=atnow
    or a->>'date' is distinct from r->>'oldDate' or a->>'time' is distinct from r->>'oldTime'
    or exists(select 1 from pintart_private.portal_changes ch where ch.appointment_id=aid and ch.status='Solicitado')
  then raise exception 'Atendimento original alterado, iniciado ou com pedido da cliente pendente.' using errcode='22023';end if;
  if not pintart_private.valid_date(r->>'newDate') or coalesce(r->>'newTime','')!~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Nova data inválida.' using errcode='22023';end if;
  new_d:=(r->>'newDate')::date;new_t:=(r->>'newTime')::time;
  if new_d+new_t<=atnow or (case when p#>'{settings,weeklyHours}' is not null or exists(select 1 from jsonb_array_elements(coalesce(p#>'{settings,agendaExceptions}','[]'::jsonb)) x where x->>'date'=new_d::text) then not pintart_private.slot_fits_work_period(p,new_d,new_t,(a->>'duration')::int,false) else new_t<start_t or new_d+new_t+(a->>'duration')::int*interval '1 minute'>new_d+end_t end) then raise exception 'Novo horário fora da disponibilidade.' using errcode='22023';end if;
  insert into pintart_private.recurring_moves(sequence_id,plan_id,appointment_id,old_date,old_time,new_date,new_time,actor,applied_version)
  values(sid,plan_id,aid,(a->>'date')::date,(a->>'time')::time,new_d,new_t,actor_id,v+1);
  p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=aid then j||jsonb_build_object('date',r->>'newDate','time',r->>'newTime','status','Confirmado') else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality items(j,ord)));
 end loop;
 for aid in select value from jsonb_array_elements_text(plan->'cancel') loop
  if aid=any(ids) then raise exception 'Atendimento repetido na proposta.' using errcode='22023';end if;ids:=array_append(ids,aid);
  select value into a from jsonb_array_elements(p->'appointments') where value->>'id'=aid;
  if not found or a->>'recurrenceId' is distinct from sid or a->>'status' not in ('Pendente','Confirmado') or (a->>'date')::date+(a->>'time')::time<=atnow
   or pintart_private.net_pix_advance(p,aid)>0 or pintart_private.cashback_discount(a)>0
   or exists(select 1 from pintart_private.portal_changes ch where ch.appointment_id=aid and ch.status='Solicitado')
  then raise exception 'Cancelamento exige revisão do atendimento, sinal, cashback ou pedidos pendentes.' using errcode='22023';end if;
  p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=aid then j||jsonb_build_object('status','Cancelado') else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality items(j,ord)));
 end loop;
 for a in select value from jsonb_array_elements(plan->'add') loop
   aid:=a->>'id';
   if aid is null or aid=any(ids) or exists(select 1 from jsonb_array_elements(p->'appointments') j where j->>'id'=aid) or a->>'recurrenceId' is distinct from sid
   or a->>'client' is distinct from seq->>'client' or a->>'service' is distinct from seq->>'service' or a->>'status' is distinct from 'Confirmado'
   or not pintart_private.valid_date(a->>'date') or coalesce(a->>'time','')!~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or (a->>'date')::date+(a->>'time')::time<=atnow
   or (case when p#>'{settings,weeklyHours}' is not null or exists(select 1 from jsonb_array_elements(coalesce(p#>'{settings,agendaExceptions}','[]'::jsonb)) x where x->>'date'=a->>'date') then not pintart_private.slot_fits_work_period(p,(a->>'date')::date,(a->>'time')::time,(a->>'duration')::int,false) else (a->>'time')::time<start_t or (a->>'date')::date+(a->>'time')::time+(a->>'duration')::int*interval '1 minute'>(a->>'date')::date+end_t end)
   then raise exception 'Novo atendimento inválido.' using errcode='22023';end if;
   ids:=array_append(ids,aid);p:=jsonb_set(p,'{appointments}',(p->'appointments')||jsonb_build_array(a));
 end loop;
 meta:=plan->'meta';
 if meta is not null and meta<>'null'::jsonb then
  if meta->>'id' is distinct from sid or meta->>'client' is distinct from seq->>'client' or meta->>'service' is distinct from seq->>'service' then raise exception 'Dados da sequência inválidos.' using errcode='22023';end if;
  p:=jsonb_set(p,'{recurrences}',(select jsonb_agg(case when j->>'id'=sid then meta else j end order by ord) from jsonb_array_elements(p->'recurrences') with ordinality items(j,ord)));
 end if;
 p:=jsonb_set(p,'{recurrencePlans}',coalesce((select jsonb_agg(j order by ord) from jsonb_array_elements(p->'recurrencePlans') with ordinality items(j,ord) where j->>'id'<>plan_id),'[]'::jsonb));
 update public.pintart_state set version=v+1,payload=p where id=1 and version=v;
 if not found then raise exception 'Painel desatualizado.' using errcode='40001';end if;
 return jsonb_build_object('version',v+1,'payload',p);
end $function$;
