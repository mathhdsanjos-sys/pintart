-- Pintart: direct booking by default, queue priority and consented vacancy communications.
-- All existing rows and settings are retained; prior explicit new-client review remains.
alter table pintart_private.relationship_notices drop constraint relationship_notices_kind_check;
alter table pintart_private.relationship_notices add constraint relationship_notices_kind_check check (kind in ('confirmation','cancellation','reschedule','reminder_24h','reminder_2h','maintenance_7d','maintenance_due','maintenance_3d','birthday','post_application','retention','wait_offer','payment_due','slot_available'));
alter table pintart_private.email_outbox drop constraint email_outbox_kind_check;
alter table pintart_private.email_outbox add constraint email_outbox_kind_check check (kind in ('confirmation','cancellation','reschedule','reminder_24h','reminder_2h','maintenance_7d','maintenance_due','maintenance_3d','academy_invite','academy_certificate','wait_offer','slot_available'));

create or replace function pintart_private.portal_approval_mode(p jsonb,sid text)
returns text language sql immutable set search_path to '' as $$
 select coalesce((select case when j->>'reviewMode' in ('always','new','automatic') then j->>'reviewMode' when j->>'approvalMode'='new' then 'new' else 'automatic' end from jsonb_array_elements(p->'services') j where j->>'id'=sid),'always')
$$;

create or replace function pintart_private.portal_category_visible(p jsonb,sid text)
returns boolean language sql stable set search_path to '' as $$
 select exists(select 1 from jsonb_array_elements(p->'services') s where s->>'id'=sid and s->'active'='true'::jsonb and not exists(
 select 1 from jsonb_array_elements(case when jsonb_typeof(p#>'{settings,portalCategoryConfig}')='array' then p#>'{settings,portalCategoryConfig}' else '[]'::jsonb end) c
 where c->>'name'=trim(coalesce(s->>'cat','')) and c->'visible'='false'::jsonb))
$$;
create or replace function pintart_private.portal_category_order(p jsonb,sid text)
returns integer language sql stable set search_path to '' as $$
 select coalesce((select min((c->>'order')::integer) from jsonb_array_elements(p->'services') s cross join lateral jsonb_array_elements(case when jsonb_typeof(p#>'{settings,portalCategoryConfig}')='array' then p#>'{settings,portalCategoryConfig}' else '[]'::jsonb end) c
 where s->>'id'=sid and c->>'name'=trim(coalesce(s->>'cat','')) and c->>'order'~'^[0-9]{1,3}$'),1000)
$$;

create or replace function pintart_private.portal_slot_bookable(p jsonb,cid text,d date,t time,dur int)
returns boolean language sql stable set search_path to '' as $$
 select coalesce(pintart_private.portal_slot_available(p,d,t,dur),false)
 and not exists(select 1 from pintart_private.portal_requests r where r.status='Solicitado' and r.appointment_date=d
 and tsrange(d+r.start_time,d+r.start_time+r.duration_minutes*interval '1 minute','[)') && tsrange(d+t,d+t+dur*interval '1 minute','[)'))
 and not exists(select 1 from pintart_private.portal_waitlist w cross join lateral unnest(case when cardinality(w.offer_times)>0 then w.offer_times else array[to_char(w.offer_time,'HH24:MI')] end) ot
 where w.status='Ofertada' and w.expires_at>now() and coalesce(w.offer_date,w.desired_date)=d and w.client_id is distinct from cid
 and tsrange(d+ot::time,d+ot::time+w.offer_duration*interval '1 minute','[)') && tsrange(d+t,d+t+dur*interval '1 minute','[)'))
$$;

create or replace function pintart_private.slot_alert_eligible(cid text)
returns boolean language sql stable set search_path to '' as $$
 select exists(select 1 from pintart_core.clients c join pintart_core.record_shape r on r.collection='clients' and r.row_id=c.id
 where c.id=cid and r.extras->'slotAlerts'='true'::jsonb and not (r.extras ? 'archivedAt'))
$$;

create or replace function pintart_private.slot_has_availability(p jsonb,d date,t time)
returns boolean language sql stable set search_path to '' as $$
 select p#>'{settings,publicOpen}'='true'::jsonb and pintart_private.working_hours(p->'settings',d) is not null
 and exists(select 1 from pintart_core.services s where s.active and pintart_private.portal_category_visible(p,s.id)
 and coalesce(pintart_private.service_item(p,s.id)->'addonOnly','false'::jsonb)<>'true'::jsonb
 and pintart_private.portal_slot_bookable(p,null,d,t,s.duration_minutes))
$$;

create or replace function pintart_private.enqueue_vacancy_email(n pintart_private.relationship_notices)
returns void language plpgsql set search_path to '' as $$
 begin
  if n.kind not in ('wait_offer','slot_available') or not pintart_private.email_eligible(n.client_id,false) then return;end if;
  insert into pintart_private.email_outbox(event_key,kind,client_id,recipient_hash,slot,expires_at)
  select 'vacancy:'||n.event_key,n.kind,c.id,encode(sha256(convert_to(c.email,'UTF8')),'hex'),n.slot,n.expires_at from pintart_core.clients c where c.id=n.client_id
  on conflict(event_key) do nothing;
 end
$$;

create or replace function pintart_private.refresh_waitlist()
returns integer language plpgsql set search_path to '' as $$
declare p jsonb; w pintart_private.portal_waitlist%rowtype; candidate pintart_private.portal_waitlist%rowtype; n pintart_private.relationship_notices%rowtype; d date; q jsonb; choices text[]; chosen time; expiry timestamptz; count_offers integer:=0; today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 perform 1 from pintart_private.state_head where id=1 for update;
 select payload into strict p from public.pintart_state where id=1;
 -- A declined/expired opportunity must not be repeatedly offered to the same person.
 update pintart_private.portal_waitlist set status='Expirada' where status='Ofertada' and (expires_at<=now() or not pintart_private.wait_enabled(p) or coalesce(offer_date,desired_date)+offer_time<=now() at time zone 'America/Sao_Paulo');
 update pintart_private.portal_waitlist set status='Expirada' where status='Aguardando'
 and not exists(select 1 from unnest(case when cardinality(desired_dates)>0 then desired_dates else array[desired_date] end) dd where dd>=today and (desired_time is null or dd+desired_time>now() at time zone 'America/Sao_Paulo'));
 if not pintart_private.wait_enabled(p) then return 0;end if;
 -- Revalidate the whole offer, including alternative dates, before giving priority.
 for w in select * from pintart_private.portal_waitlist where status='Ofertada' order by created_at,id loop
  if not exists(select 1 from unnest(case when cardinality(w.offer_times)>0 then w.offer_times else array[to_char(w.offer_time,'HH24:MI')] end) ot
   where pintart_private.portal_slot_bookable(p,w.client_id,coalesce(w.offer_date,w.desired_date),ot::time,w.offer_duration)) then
   update pintart_private.portal_waitlist set status='Expirada' where id=w.id;
  end if;
 end loop;
 -- A single compatible slot per waiter; order by original arrival, not newest edits.
 for w in select * from pintart_private.portal_waitlist where status='Aguardando' order by created_at,id for update loop
  if not pintart_private.portal_owner_ok(w.client_id,w.owner_uid) or not pintart_private.portal_category_visible(p,w.service_id)
   or exists(select 1 from pintart_private.portal_waitlist other where other.client_id=w.client_id and other.status='Ofertada' and other.expires_at>now())
   or w.reminder_text is distinct from coalesce(pintart_private.service_item(p,w.service_id)->>'addonReminder','') then continue;end if;
  for d in select distinct dd from unnest(case when cardinality(w.desired_dates)>0 then w.desired_dates else array[w.desired_date] end) dd where dd>=today order by dd loop
   begin
    q:=pintart_private.portal_quote_addons(p,w.client_id,w.service_id,d,w.addons);
   exception when invalid_parameter_value or invalid_text_representation or datetime_field_overflow then continue;end;
   candidate:=w;candidate.desired_date:=d;
   choices:=pintart_private.manual_wait_candidates(p,candidate,(q->>'duration')::int);
   if cardinality(choices)=0 then continue;end if;
   chosen:=choices[1]::time;
   expiry:=least(now()+make_interval(mins=>least(1440,greatest(5,coalesce((p#>>'{settings,waitMinutes}')::integer,45)))),(d+chosen) at time zone 'America/Sao_Paulo');
   if expiry<=now() then continue;end if;
   update pintart_private.portal_waitlist set status='Ofertada',offer_date=d,offer_time=chosen,offer_times=array[to_char(chosen,'HH24:MI')],offer_price=(q->>'price')::numeric,offer_duration=(q->>'duration')::int,expires_at=expiry,offered_by=null where id=w.id;
   insert into pintart_private.relationship_notices(event_key,kind,client_id,subject_id,slot,due_on,expires_at)
   values('wait:'||w.id::text||':'||extract(epoch from expiry)::text,'wait_offer',w.client_id,w.id::text,d+chosen,d,expiry)
   on conflict(event_key) do nothing returning * into n;
   if found then perform pintart_private.enqueue_vacancy_email(n);end if;
   count_offers:=count_offers+1;exit;
  end loop;
 end loop;
 return count_offers;
end
$$;

create or replace function pintart_private.slot_alert(args jsonb)
returns jsonb language plpgsql set search_path to '' as $$
declare p jsonb; d date; t time; audience text:=args->>'audience'; c record; n pintart_private.relationship_notices%rowtype; count_sent int:=0; expiry timestamptz; event text;
begin
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
 if audience not in ('waitlist','selected','all') or coalesce(args->>'time','')!~'^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Selecione horário e público válidos.' using errcode='22023';end if;
 d:=(args->>'date')::date;t:=(args->>'time')::time;
 perform 1 from pintart_private.state_head where id=1 for update;
 select payload into strict p from public.pintart_state where id=1;
 if d+t<=now() at time zone 'America/Sao_Paulo' or pintart_private.working_hours(p->'settings',d) is null then raise exception 'Horário passado ou fora do expediente.' using errcode='22023';end if;
 perform pintart_private.refresh_waitlist();
 if audience='waitlist' then
  select count(*) into count_sent from pintart_private.portal_waitlist w where status='Ofertada' and expires_at>now() and coalesce(offer_date,desired_date)=d and offer_time=t;
  return jsonb_build_object('count',count_sent,'message',case when count_sent>0 then 'A oferta prioritária da fila está registrada.' else 'Nenhuma inscrição compatível para este horário. Confira outros horários ou clientes autorizadas.' end);
 end if;
 if not pintart_private.slot_has_availability(p,d,t) then raise exception 'Vaga preenchida, bloqueada ou reservada temporariamente para a fila de espera.' using errcode='22023';end if;
 if audience='selected' and (jsonb_typeof(args->'client_ids') is distinct from 'array' or jsonb_array_length(args->'client_ids') not between 1 and 200) then raise exception 'Selecione até 200 clientes autorizadas.' using errcode='22023';end if;
 expiry:=least((d+t) at time zone 'America/Sao_Paulo',now()+interval '24 hours');
 -- Dedupe by client and slot; bounded fanout and existing email daily budget.
 for c in select cl.id from pintart_core.clients cl where pintart_private.slot_alert_eligible(cl.id)
  and (audience='all' or args->'client_ids' ? cl.id) order by cl.id limit 240 loop
  event:='slot:'||c.id||':'||to_char(d+t,'YYYY-MM-DD HH24:MI');
  insert into pintart_private.relationship_notices(event_key,kind,client_id,subject_id,slot,due_on,expires_at)
  values(event,'slot_available',c.id,event,d+t,d,expiry) on conflict(event_key) do nothing returning * into n;
  if found then count_sent:=count_sent+1;perform pintart_private.enqueue_vacancy_email(n);end if;
 end loop;
 return jsonb_build_object('count',count_sent,'message',count_sent||' aviso(s) registrados; envios por e-mail respeitam consentimento e limite diário.');
end
$$;
revoke all on function pintart_private.portal_category_visible(jsonb,text),pintart_private.portal_category_order(jsonb,text),pintart_private.portal_slot_bookable(jsonb,text,date,time,integer),pintart_private.slot_alert_eligible(text),pintart_private.slot_has_availability(jsonb,date,time),pintart_private.enqueue_vacancy_email(pintart_private.relationship_notices),pintart_private.slot_alert(jsonb) from public,anon,authenticated;

CREATE OR REPLACE FUNCTION pintart_private.portal_quote(p jsonb, cid text, sid text, d date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare s pintart_core.services%rowtype; c pintart_core.clients%rowtype;
  today date := (now() at time zone 'America/Sao_Paulo')::date;
  cfg jsonb := p->'settings'; custom_duration text; dur integer; price numeric;
  days_text text; wd text; months integer;
begin
  if coalesce(cfg->>'publicOpen','false') <> 'true' then raise exception 'A agenda online está fechada.' using errcode='22023'; end if;
  if d is null or d<today then raise exception 'Escolha uma data atual ou futura.' using errcode='22023'; end if;
  months := coalesce((cfg->>'months')::integer,3);
  if months not between 1 and 24 or d> (today + make_interval(months=>months))::date then
    raise exception 'Data fora da janela de agendamento.' using errcode='22023';
  end if;
  if pintart_private.working_hours(cfg,d) is null then raise exception 'Este dia não está liberado para agendamento online.' using errcode='22023';end if;
  select * into s from pintart_core.services where id=sid and active and pintart_private.portal_category_visible(p,sid);
  select * into c from pintart_core.clients where id=cid;
  if s.id is null or c.id is null or pintart_private.service_item(p,sid)->'addonOnly'='true'::jsonb then raise exception 'Serviço ou cadastro indisponível.' using errcode='22023'; end if;
  if s.maximum_days>0 and c.last_visit is not null and d>c.last_visit+s.maximum_days then
    raise exception 'Prazo de manutenção excedido. Consulte o estúdio.' using errcode='22023';
  end if;
  if c.no_show_count>=coalesce((cfg->>'maxNoShow')::integer,3) and cfg->>'noShowAction'='Bloquear' then
    raise exception 'Agendamento online indisponível. Consulte o estúdio.' using errcode='22023';
  end if;
  select j->'custom'->>sid into custom_duration from jsonb_array_elements(p->'clients') x(j) where j->>'id'=cid;
  dur:=coalesce(custom_duration::integer,s.duration_minutes+pintart_private.note_extra_minutes(
    (select j->>'notes' from jsonb_array_elements(p->'clients') x(j) where j->>'id'=cid),s.name));
  if dur not between 5 and 1440 then raise exception 'Duração inválida.' using errcode='22023'; end if;
  select r.price into price from pintart_core.price_revisions r where r.service_id=sid and r.effective_date<=d order by r.effective_date desc limit 1;
  return jsonb_build_object('duration',dur,'price',coalesce(price,s.base_price),'name',s.name);
end $function$;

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
      from generate_series(d+pintart_private.day_start(p,d),
        d+pintart_private.day_end(p,d)-duration*interval '1 minute',interval '30 minutes') x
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

CREATE OR REPLACE FUNCTION pintart_private.portal_gateway(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare cid text; result jsonb; p jsonb; d date; sid text; reqs jsonb; revised jsonb; t jsonb; alt text; sv pintart_core.services%rowtype; cl pintart_core.clients%rowtype;
begin
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>12000 then raise exception 'Dados inválidos.' using errcode='22023';end if;
 if action='admin_product_metrics' then return pintart_private.portal_product_report(args);end if;
 if action='product_event' then return pintart_private.portal_record_product(pintart_private.portal_identity(),args);end if;
 if action='admin_acceptances' then
  if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
  return coalesce((select jsonb_agg(q.item order by q.item->>'accepted_at' desc) from
    (select jsonb_build_object('name',c.name,'kind',a.kind,'content',a.content,'accepted_at',a.accepted_at) item from pintart_private.portal_acknowledgments a join pintart_core.clients c on c.id=a.client_id where (args->>'client_id' is null or c.id=args->>'client_id') order by a.accepted_at desc limit 250) q),'[]'::jsonb);
 end if;
 if action in ('requirements','accept_requirements','slots','request','wait_join','wait_accept','change_slots','change_request') then
  cid:=pintart_private.portal_identity();
  if cid is null then raise exception 'Acesso negado.' using errcode='42501';end if;
  if action in ('slots','request','wait_join','wait_accept','change_request') then perform 1 from pintart_private.state_head where id=1 for update;else perform 1 from pintart_private.state_head where id=1 for share;end if;
  reqs:=pintart_private.portal_requirements(cid);
  if action='requirements' then return reqs;end if;
  if action='accept_requirements' then
   perform pintart_private.portal_accept_items(cid,reqs,args->'accepted');return jsonb_build_object('ok',true);
  end if;
  if jsonb_array_length(reqs)>0 then raise exception 'Leia e confirme os termos e comunicados atualizados antes de agendar.' using errcode='22023';end if;
 end if;
 if action in ('slots','request','wait_accept') then perform pintart_private.refresh_waitlist();end if;
 if action in ('slots','request') then
  d:=(args->>'date')::date;sid:=args->>'service_id';
  select payload into p from public.pintart_state where id=1;
  -- Replacement suggestion is only returned for a valid date/service, never silently changes the request.
  if action='slots' then
   select * into sv from pintart_core.services where id=sid and active;
   select * into cl from pintart_core.clients where id=cid;
   if sv.id is not null and sv.maximum_days>0 and cl.last_visit is not null and d>cl.last_visit+sv.maximum_days then
    select j->>'replace' into alt from jsonb_array_elements(p->'services') j where j->>'id'=sid;
    if alt is not null and alt<>sid and exists(select 1 from pintart_core.services where id=alt and active) then
     t:=pintart_private.portal_quote(p,cid,alt,d);
     return jsonb_build_object('replacement',jsonb_build_object('id',alt,'name',t->>'name','price',t->'price','duration',t->'duration'),'slots','[]'::jsonb);
    end if;
   end if;
  end if;
  revised:=pintart_private.portal_price_item(sid,d);
  if action='request' and revised is not null and not exists(select 1 from pintart_private.portal_acknowledgments a where a.client_id=cid and a.kind='price' and a.subject_id=revised->>'id' and a.version=revised->>'version') then
   if args->>'price_ack' is distinct from revised->>'version' then raise exception 'Confirme a ciência do reajuste programado antes de solicitar o horário.' using errcode='22023';end if;
   insert into pintart_private.portal_acknowledgments(client_id,kind,subject_id,version,content) values(cid,'price',revised->>'id',revised->>'version',revised) on conflict(client_id,kind,subject_id,version) do nothing;
  end if;
 end if;
 result:=pintart_private.portal_loyalty_wait(action,args);
 if action='catalog' then return result||jsonb_build_object('content',pintart_private.portal_content());end if;
 if action='slots' then
  if revised is not null and not exists(select 1 from pintart_private.portal_acknowledgments a where a.client_id=cid and a.kind='price' and a.subject_id=revised->>'id' and a.version=revised->>'version') then result:=result||jsonb_build_object('price_ack',revised);end if;
  if p#>'{settings,group}'='true'::jsonb and jsonb_array_length(coalesce(result->'slots','[]'::jsonb))>0 then
   select coalesce(jsonb_agg(x.time order by x.time),'[]'::jsonb) into t from jsonb_array_elements_text(result->'slots') x(time) where exists(
     select 1 from pintart_core.appointments a where a.appointment_date=d and a.status in ('Pendente','Confirmado')
      and (a.start_time+a.duration_minutes*interval '1 minute'=x.time::time or x.time::time+(result->>'duration')::int*interval '1 minute'=a.start_time));
   if jsonb_array_length(t)=0 then t:=jsonb_build_array(result->'slots'->0);end if;
   result:=result||jsonb_build_object('recommended',t);
  end if;
 end if;
 return result;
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
     if d+choice::time<=now() at time zone 'America/Sao_Paulo' or choice::time<pintart_private.day_start(p,d)
     or d+choice::time+(q->>'duration')::int*interval '1 minute'>d+pintart_private.day_end(p,d)
     or mod(extract(epoch from choice::time-pintart_private.day_start(p,d))::int,1800)<>0
     then raise exception 'Escolha horários futuros dentro do expediente, em intervalos de 30 minutos.' using errcode='22023';end if;
   end loop;
   if nullif(args->>'desired_time','') is not null then
    if period<>'any' or (args->>'desired_time')!~'^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário desejado inválido.' using errcode='22023';end if;
    wanted:=(args->>'desired_time')::time;
    if d+wanted<=now() at time zone 'America/Sao_Paulo' or wanted<pintart_private.day_start(p,d)
     or d+wanted+(q->>'duration')::int*interval '1 minute'>d+pintart_private.day_end(p,d)
     or mod(extract(epoch from wanted-pintart_private.day_start(p,d))::int,1800)<>0 then raise exception 'Escolha um horário futuro de atendimento, em intervalos de 30 minutos.' using errcode='22023';end if;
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

CREATE OR REPLACE FUNCTION pintart_private.manual_wait_candidates(p jsonb, w pintart_private.portal_waitlist, dur integer)
 RETURNS text[]
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select coalesce(array_agg(to_char(t,'HH24:MI') order by t),'{}'::text[])
 from generate_series(w.desired_date+pintart_private.day_start(p,w.desired_date),
 w.desired_date+pintart_private.day_end(p,w.desired_date)-dur*interval '1 minute',interval '30 minutes') x(t)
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

CREATE OR REPLACE FUNCTION pintart_private.relationship_notice_valid(n pintart_private.relationship_notices)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare c pintart_core.clients%rowtype; a pintart_core.appointments%rowtype; t date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 if n.withdrawn_at is not null or n.expires_at<=now() then return false;end if;
 select * into c from pintart_core.clients where id=n.client_id;
 if not found then return false;end if;
 if n.kind in ('confirmation','cancellation','reschedule','reminder_24h','reminder_2h') then
  select * into a from pintart_core.appointments where id=n.subject_id and client_id=c.id;
  return found and a.status=n.expected_status and a.appointment_date+a.start_time=n.slot
    and (n.kind not like 'reminder_%' or c.consent and pintart_private.relationship_rule('r1'));
 elsif n.kind like 'maintenance_%' then
  return c.consent and pintart_private.relationship_rule('r2') and n.due_on=pintart_private.maintenance_due_date(c.id) and pintart_private.email_no_future_booking(c.id);
 elsif n.kind='birthday' then
  return c.consent and pintart_private.relationship_rule('r3') and n.due_on=t and extract(month from c.birth_date)=extract(month from t) and extract(day from c.birth_date)=extract(day from t);
 elsif n.kind in ('post_application','retention') then
  return c.consent and pintart_private.relationship_rule(case when n.kind='retention' then 'r5' else 'r4' end)
    and exists(select 1 from pintart_core.appointments visit where visit.id=n.subject_id and visit.client_id=c.id and visit.status='Concluído')
    and (n.kind<>'retention' or pintart_private.email_no_future_booking(c.id));
 elsif n.kind='wait_offer' then
  return exists(select 1 from pintart_private.portal_waitlist w where w.id::text=n.subject_id and w.client_id=c.id and w.status='Ofertada' and w.expires_at>now() and coalesce(w.offer_date,w.desired_date)+w.offer_time=n.slot and w.expires_at=n.expires_at);
 elsif n.kind='slot_available' then
  return pintart_private.slot_alert_eligible(c.id) and pintart_private.slot_has_availability(pintart_core.reconstruct_state(),n.slot::date,n.slot::time);
 elsif n.kind='payment_due' then
  return coalesce((pintart_private.customer_balance_summary(c.id)->>'overdue')::numeric,0)>0;
 end if;
 return false;
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.relationship_message(n pintart_private.relationship_notices)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare title text; msg text; time_label text:=to_char(n.slot,'DD/MM/YYYY "às" HH24:MI'); tab text:='booking';
begin
 case n.kind
 when 'confirmation' then title:='Atendimento confirmado';msg:='Seu atendimento foi confirmado para '||time_label||'.';
 when 'cancellation' then title:='Atendimento cancelado';msg:='Seu atendimento de '||time_label||' foi cancelado. Você pode solicitar outro horário na agenda.';
 when 'reschedule' then title:='Horário atualizado';msg:='Seu horário mudou de '||to_char(n.previous_slot,'DD/MM/YYYY "às" HH24:MI')||' para '||time_label||'.'||case when n.expected_status='Pendente' then ' A confirmação ainda está pendente.' else '' end;
 when 'reminder_24h' then title:='Lembrete de atendimento';msg:='Seu atendimento está chegando: '||time_label||'.';
 when 'reminder_2h' then title:='Seu atendimento está próximo';msg:='Lembramos do seu horário de hoje, '||time_label||'.';
 when 'birthday' then title:='Feliz aniversário!';msg:='A Pintart deseja a você um dia especial, cheio de carinho e beleza.';tab:='overview';
 when 'post_application' then title:='Como estão suas unhas?';msg:='Queremos saber como está a sua aplicação. Se precisar de orientação ou reparo, fale com o estúdio.';tab:='overview';
 when 'retention' then title:='Reserve sua próxima visita';msg:='Ainda não encontramos um próximo atendimento reservado. Consulte os horários disponíveis para cuidar das suas unhas.';
 when 'wait_offer' then title:='Uma vaga está disponível';msg:='Uma vaga compatível surgiu em '||time_label||'. Confira a oferta na agenda antes do prazo indicado.';
 when 'slot_available' then title:='Horário disponível';msg:='A Pintart tem uma vaga em '||time_label||'. Consulte os serviços e confirme seu agendamento enquanto houver disponibilidade.';
 when 'payment_due' then title:='Confira seus pagamentos';msg:='Há informações de pagamento para revisar. Consulte sua visão geral e fale com o estúdio se já tiver regularizado.';tab:='overview';
 else title:='Manutenção das unhas';msg:='Previsão de manutenção: '||to_char(n.due_on,'DD/MM/YYYY')||'. Consulte a agenda para reservar sua próxima visita.';
 end case;
 return jsonb_build_object('title',title,'message',msg,'tab',tab);
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.relationship_admin(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); notice_row pintart_private.relationship_notices%rowtype; client_row pintart_core.clients%rowtype; rows jsonb; rid uuid; d date; cfg pintart_private.relationship_daily_config%rowtype; msg jsonb; template text; service_name text; history_from date; history_to date; history_offset integer:=0; history_total bigint; latest jsonb; snapshot jsonb;
begin
 if uid is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501';end if;
 if action='slot_alert' then return pintart_private.slot_alert(args);end if;
 if action='refresh' then perform pintart_private.relationship_refresh();action:='list';end if;
 if action='list' then
  select coalesce(jsonb_agg(x order by (x->>'created_at')::timestamptz desc),'[]'::jsonb) into rows
   from (select jsonb_build_object('id',n.id,'kind',n.kind,'label',c.name,'created_at',n.created_at,'expires_at',n.expires_at,'read_at',n.read_at,'manual_sent_at',n.manual_sent_at,'manual_dismissed_at',n.manual_dismissed_at,
    'active',pintart_private.relationship_notice_valid(n),'whatsapp_allowed',n.kind not in ('birthday','post_application','retention') and c.consent and coalesce(c.phone,'')~'^\+55[0-9]{10,11}$')||pintart_private.relationship_message(n) x
    from pintart_private.relationship_notices n join pintart_core.clients c on c.id=n.client_id where n.created_at>=now()-interval '90 days'
    order by (n.manual_sent_at is null and n.manual_dismissed_at is null and pintart_private.relationship_notice_valid(n)) desc,n.created_at desc limit 250) z;
  return jsonb_build_object('rows',rows);
 elsif action in ('preview','sent','dismiss') then
  rid:=(args->>'id')::uuid;select * into notice_row from pintart_private.relationship_notices where id=rid for update;
  if not found or notice_row.manual_sent_at is not null or notice_row.manual_dismissed_at is not null then raise exception 'Contato já tratado ou indisponível.' using errcode='22023';end if;
  if action='dismiss' then update pintart_private.relationship_notices set manual_dismissed_at=now(),manual_dismissed_by=uid where id=rid;return jsonb_build_object('ok',true);end if;
  if notice_row.kind in ('birthday','post_application','retention') then raise exception 'Use a fila de pós-venda para esse contato.' using errcode='22023';end if;
  select * into client_row from pintart_core.clients where id=notice_row.client_id;
  if not found or not client_row.consent or coalesce(client_row.phone,'')!~'^\+55[0-9]{10,11}$' or not pintart_private.relationship_notice_valid(notice_row) then raise exception 'Contato não autorizado, expirado ou substituído.' using errcode='22023';end if;
  if notice_row.kind in ('maintenance_7d','maintenance_due','maintenance_3d','payment_due') and ((now() at time zone 'America/Sao_Paulo')::time<coalesce((select (value #>> '{}')::time from pintart_core.document_properties where section='settings' and property='careStart'),'09:00'::time) or (now() at time zone 'America/Sao_Paulo')::time>=coalesce((select (value #>> '{}')::time from pintart_core.document_properties where section='settings' and property='careEnd'),'18:00'::time)) then raise exception 'Contato fora da janela de relacionamento.' using errcode='22023';end if;
  if action='preview' then
    msg:=pintart_private.relationship_message(notice_row);
    if notice_row.kind in ('reminder_24h','reminder_2h','maintenance_7d','maintenance_due','maintenance_3d') then
      select left(attributes->>'text',2000) into template from pintart_core.flex_records where collection='rules' and row_id=case when notice_row.kind like 'reminder_%' then 'r1' else 'r2' end;
      select sv.name into service_name from pintart_core.appointments ap join pintart_core.services sv on sv.id=ap.service_id where ap.id=notice_row.subject_id;
      if coalesce(trim(template),'')<>'' then
        template:=replace(replace(replace(replace(template,'{{nome_cliente}}',split_part(client_row.name,' ',1)),'{{data}}',to_char(coalesce(notice_row.slot::date,notice_row.due_on),'DD/MM/YYYY')),'{{horario}}',coalesce(to_char(notice_row.slot,'HH24:MI'),'')),'{{procedimento}}',coalesce(service_name,'manutenção'));
        msg:=msg||jsonb_build_object('message',template||E'\n\n'||(msg->>'message'));
      end if;
    end if;
    return jsonb_build_object('phone',client_row.phone,'label',client_row.name)||msg;
  end if;
  if args->'confirmed' is distinct from 'true'::jsonb then raise exception 'Confirme somente após o envio manual.' using errcode='22023';end if;
  update pintart_private.relationship_notices set manual_sent_at=now(),manual_sent_by=uid where id=rid;return jsonb_build_object('ok',true);
 elsif action='daily_config' then
  if jsonb_typeof(args->'enabled') is distinct from 'boolean' then raise exception 'Configuração inválida.' using errcode='22023';end if;
  update pintart_private.relationship_daily_config set enabled=(args->>'enabled')::boolean,updated_at=now(),updated_by=uid where id=1;
  action:='daily_list';
 elsif action='daily_generate' then
  d:=(args->>'date')::date;perform pintart_private.relationship_report(d,false);action:='daily_list';
 end if;
 if action='daily_detail' then
  if coalesce(args->>'id','') !~ '^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$' then raise exception 'Resumo inválido.' using errcode='22023';end if;
  rid:=(args->>'id')::uuid;
  select to_jsonb(r),pdf.snapshot into latest,snapshot from pintart_private.relationship_daily_reports r
   left join pintart_private.relationship_daily_pdf pdf on pdf.report_id=r.id where r.id=rid;
  if not found then raise exception 'Resumo não localizado.' using errcode='22023';end if;
  return jsonb_build_object('row',latest,'snapshot',snapshot);
 end if;
 if action='daily_list' then
  if coalesce(args->>'from','')<>'' then
   if args->>'from' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Data inicial inválida.' using errcode='22023';end if;
   history_from:=(args->>'from')::date;
  end if;
  if coalesce(args->>'to','')<>'' then
   if args->>'to' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Data final inválida.' using errcode='22023';end if;
   history_to:=(args->>'to')::date;
  end if;
  if history_from>history_to or history_from>(now() at time zone 'America/Sao_Paulo')::date
   or history_to>(now() at time zone 'America/Sao_Paulo')::date then raise exception 'Período inválido.' using errcode='22023';end if;
  if coalesce(args->>'offset','0') !~ '^[0-9]{1,7}$' then raise exception 'Página inválida.' using errcode='22023';end if;
  history_offset:=coalesce((args->>'offset')::int,0);
  if history_offset>1000000 then raise exception 'Página inválida.' using errcode='22023';end if;
  select * into strict cfg from pintart_private.relationship_daily_config where id=1;
  select count(*) into history_total from pintart_private.relationship_daily_reports r
   where (history_from is null or r.report_date>=history_from) and (history_to is null or r.report_date<=history_to);
  select coalesce(jsonb_agg(to_jsonb(r) order by r.report_date desc,r.generated_at desc,r.id desc),'[]'::jsonb) into rows
   from (select r.*,exists(select 1 from pintart_private.relationship_daily_pdf pdf where pdf.report_id=r.id) pdf_available
    from pintart_private.relationship_daily_reports r
    where (history_from is null or r.report_date>=history_from) and (history_to is null or r.report_date<=history_to)
    order by r.report_date desc,r.generated_at desc,r.id desc limit 30 offset history_offset) r;
  select to_jsonb(r) into latest from pintart_private.relationship_daily_reports r order by r.report_date desc,r.generated_at desc,r.id desc limit 1;
  return jsonb_build_object('enabled',cfg.enabled,'mode','after_last_appointment','time',to_char(cfg.report_at,'HH24:MI'),'rows',rows,'latest',latest,'history_total',history_total,'history_offset',history_offset,'history_limit',30,
  'today_pending',(select count(*) from pintart_core.appointments a where a.appointment_date=(now() at time zone 'America/Sao_Paulo')::date and a.status in ('Pendente','Confirmado')),
  'today_completed',(select count(*) from pintart_core.appointments a where a.completed_at=(now() at time zone 'America/Sao_Paulo')::date and a.status='Concluído'),
  'health',pintart_private.daily_report_health(),
  'today_generated',exists(select 1 from pintart_private.relationship_daily_reports r where r.report_date=(now() at time zone 'America/Sao_Paulo')::date and r.automatic),'email_enabled',cfg.email_enabled,'email_recipient',cfg.email_recipient,
  'email_test_recipients',coalesce((select jsonb_agg(distinct t.recipient) from pintart_private.email_test_outbox t where t.kind='test' and t.status='accepted' and t.recipient='pintartesmalteriaa@gmail.com' and t.completed_at>now()-interval '7 days'),'[]'::jsonb),
  'email_events',coalesce((select jsonb_agg(jsonb_build_object('report_id',t.report_id,'status',t.status,'created_at',t.created_at,'attempted_at',t.attempted_at,'completed_at',t.completed_at,'expires_at',t.expires_at) order by t.created_at desc) from (select e.* from pintart_private.email_test_outbox e where e.kind='daily_summary' and exists(select 1 from jsonb_array_elements(rows) x where (x->>'id')::uuid=e.report_id) order by e.created_at desc) t),'[]'::jsonb));
 end if;
 raise exception 'Operação inválida.' using errcode='22023';
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.relationship_refresh()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare t date:=(now() at time zone 'America/Sao_Paulo')::date; lt timestamp:=now() at time zone 'America/Sao_Paulo'; p jsonb; count_rows integer; n pintart_private.relationship_notices%rowtype;
begin
 perform pg_advisory_xact_lock(hashtextextended('pintart_relationship_refresh',0));
 perform 1 from pintart_private.state_head where id=1 for share;
 p:=pintart_core.reconstruct_state();
 with candidates as (
  select w.kind||':'||a.id||':'||to_char(a.appointment_date+a.start_time,'YYYY-MM-DD HH24:MI') event_key,w.kind,a.client_id,a.id subject_id,a.appointment_date+a.start_time slot,'Confirmado'::text expected_status,null::date due_on,((a.appointment_date+a.start_time) at time zone 'America/Sao_Paulo') expires_at
  from pintart_core.appointments a join pintart_core.clients c on c.id=a.client_id
  cross join (values('reminder_24h',interval '24 hours',interval '22 hours'),('reminder_2h',interval '2 hours',interval '30 minutes')) w(kind,max_before,min_before)
  where a.status='Confirmado' and c.consent and pintart_private.relationship_rule('r1') and a.appointment_date between t and t+2
    and ((a.appointment_date+a.start_time) at time zone 'America/Sao_Paulo')>now()+w.min_before and ((a.appointment_date+a.start_time) at time zone 'America/Sao_Paulo')<=now()+w.max_before
  union all
  select w.kind||':'||c.id||':'||d.due::text,w.kind,c.id,c.id,null,null,d.due,(t+1)::timestamp at time zone 'America/Sao_Paulo'
  from pintart_core.clients c cross join lateral (select pintart_private.maintenance_due_date(c.id) due) d
  cross join (values('maintenance_7d',7),('maintenance_due',0),('maintenance_3d',-3)) w(kind,offset_days)
  where lt::time>=time '09:00' and d.due=t+w.offset_days and c.consent and pintart_private.relationship_rule('r2') and pintart_private.email_no_future_booking(c.id)
  union all
  select 'birthday:'||c.id||':'||t,'birthday',c.id,c.id,null,null,t,(t+1)::timestamp at time zone 'America/Sao_Paulo'
  from pintart_core.clients c where lt::time>=time '09:00' and c.consent and pintart_private.relationship_rule('r3') and extract(month from c.birth_date)=extract(month from t) and extract(day from c.birth_date)=extract(day from t)
  union all
  select 'care:'||a.id::text,a.kind,a.details->>'client_id',a.subject_id,null,null,a.due_on,((a.details->>'due_at')::timestamptz+interval '7 days')
  from pintart_private.automation_alerts a where a.kind in ('post_application','retention') and a.status='open' and pintart_private.care_eligibility(a,p)='ready' and (a.details->>'due_at')::timestamptz+interval '7 days'>now()
  union all
  select 'wait:'||w.id::text||':'||extract(epoch from w.expires_at)::text,'wait_offer',w.client_id,w.id::text,coalesce(w.offer_date,w.desired_date)+w.offer_time,null,coalesce(w.offer_date,w.desired_date),w.expires_at
  from pintart_private.portal_waitlist w where w.status='Ofertada' and w.expires_at>now()
  union all
  select 'payment:'||c.id||':'||date_trunc('week',t::timestamp)::date,'payment_due',c.id,c.id,null,null,t,((date_trunc('week',t::timestamp)::date+7)::timestamp at time zone 'America/Sao_Paulo')
  from pintart_core.clients c where lt::time>=time '09:00' and coalesce((pintart_private.customer_balance_summary(c.id)->>'overdue')::numeric,0)>0
 )
 insert into pintart_private.relationship_notices(event_key,kind,client_id,subject_id,slot,expected_status,due_on,expires_at)
 select event_key,kind,client_id,subject_id,slot,expected_status,due_on,expires_at from candidates on conflict(event_key) do nothing;
 get diagnostics count_rows=row_count;
 for n in select * from pintart_private.relationship_notices a where kind='wait_offer' and expires_at>now() and pintart_private.relationship_notice_valid(a) loop
  perform pintart_private.enqueue_vacancy_email(n);
 end loop;
 return count_rows;
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.email_payload(o pintart_private.email_outbox)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare c pintart_core.clients%rowtype; a pintart_core.appointments%rowtype; svc text;
  subject text; line text; detail text; plain text; html text; course_title text; cert jsonb; is_maintenance boolean:=o.kind like 'maintenance_%'; n pintart_private.relationship_notices%rowtype; message jsonb;
begin
 if o.expires_at<=now() or not pintart_private.email_eligible(o.client_id,is_maintenance) then return null; end if;
 select * into c from pintart_core.clients where id=o.client_id;
 if not found or encode(sha256(convert_to(c.email,'UTF8')),'hex') is distinct from o.recipient_hash then return null; end if;
 if o.kind in ('wait_offer','slot_available') then
   select * into n from pintart_private.relationship_notices where event_key=substring(o.event_key from 9) and client_id=o.client_id and kind=o.kind;
   if not found or not pintart_private.relationship_notice_valid(n) then return null;end if;
   message:=pintart_private.relationship_message(n);
   return jsonb_build_object('sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
     'replyTo',jsonb_build_object('email','pintartesmalteriaa@gmail.com'),'to',jsonb_build_array(jsonb_build_object('email',c.email)),
     'subject','Pintart | '||(message->>'title'),'textContent',(message->>'message')||E'\n\nAcesse sua agenda: https://pintart-esmalteria.netlify.app/studio/cliente.html\n\nA vaga não é um atendimento confirmado. Confira a disponibilidade no portal.',
     'tags',jsonb_build_array('pintart-notificacao',o.kind),'headers',jsonb_build_object('idempotencyKey',o.id::text));
 end if;
 if o.kind='academy_certificate' then
   select pintart_private.academy_certificate_snapshot(o) into cert;
   if cert is null then return null;end if;
   return jsonb_build_object('sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
     'replyTo',jsonb_build_object('email','pintartesmalteriaa@gmail.com'),'to',jsonb_build_array(jsonb_build_object('email',c.email)),
     'subject','Pintart | Seu certificado de conclusão está pronto','textContent',pintart_private.academy_certificate_text(cert)||E'\n\nSegue o certificado em PDF no anexo deste e-mail.',
     'tags',jsonb_build_array('pintart-notificacao','academy_certificate'),'headers',jsonb_build_object('idempotencyKey',o.id::text));
 end if;
 if o.kind='academy_invite' then
   select cr.title into course_title from pintart_private.academy_enrollments en join pintart_private.academy_courses cr on cr.id=en.course_id
    where o.event_key='academy_invite:'||en.id::text and en.client_id=o.client_id and en.active and cr.active;
   if not found or not pintart_private.phone_identity_enabled(o.client_id) then return null;end if;
   return jsonb_build_object('sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
     'replyTo',jsonb_build_object('email','pintartesmalteriaa@gmail.com'),'to',jsonb_build_array(jsonb_build_object('email',c.email)),
     'subject','Pintart | Seu acesso ao curso foi liberado','textContent',pintart_private.academy_invite_text(o.client_id,course_title),
     'tags',jsonb_build_array('pintart-notificacao','academy_invite'),'headers',jsonb_build_object('idempotencyKey',o.id::text));
 end if;
 if is_maintenance then
   if o.maintenance_due is distinct from pintart_private.maintenance_due_date(o.client_id)
      or not pintart_private.email_no_future_booking(o.client_id) then return null; end if;
   subject:='Hora de cuidar das suas unhas | Pintart';
   line:='O período recomendado para sua manutenção está próximo.';
   detail:='Previsão de manutenção: '||to_char(o.maintenance_due,'DD/MM/YYYY')||'. Entre em contato com o estúdio para reservar um horário.';
 else
   select * into a from pintart_core.appointments where id=o.appointment_id and client_id=o.client_id;
   if not found or (a.appointment_date+a.start_time) is distinct from o.slot
      or a.status is distinct from o.expected_status then return null; end if;
   if o.kind<>'cancellation' and (o.slot at time zone 'America/Sao_Paulo')<=now() then return null; end if;
   select s.name into svc from pintart_core.services s where s.id=a.service_id;
   if svc is null then return null; end if;
   detail:='Horário: '||to_char(o.slot,'DD/MM/YYYY "às" HH24:MI')||' (horário de Brasília).';
   case o.kind
     when 'confirmation' then subject:='Agendamento confirmado | Pintart'; line:='Seu atendimento foi confirmado! Você pode consultar o valor e as opções de Pix no portal: https://pintart-esmalteria.netlify.app/studio/cliente.html';
     when 'cancellation' then subject:='Agendamento cancelado | Pintart'; line:='Seu atendimento foi cancelado.';
     when 'reschedule' then subject:='Agendamento reagendado | Pintart'; line:='Seu horário foi atualizado.'; detail:='Horário anterior: '||to_char(o.old_slot,'DD/MM/YYYY "às" HH24:MI')||'. Novo '||lower(detail)||case when a.status='Pendente' then ' A reserva continua pendente de confirmação.' else '' end;
     else subject:='Lembrete de atendimento | Pintart'; line:='Seu atendimento está chegando!';
   end case;
   -- Keep the email succinct: avoid exposing procedure, balances or notes.
 end if;
 plain:='Olá! '||line||E'\n\n'||detail||E'\n\nSe precisar de ajuda, responda a este e-mail.\nPintart Esmalteria';
 html:='<html lang="pt-BR"><body style="margin:0;background:#f7f3ef;color:#182539;font-family:Arial,sans-serif"><div style="padding:32px 12px"><div style="max-width:560px;margin:auto;background:#fffaf6;border:1px solid #e9ddd4;border-radius:12px;padding:32px"><p style="font-family:Georgia,serif;font-size:28px;font-weight:bold;color:#182539;margin:0 0 20px">Pintart</p><h1 style="font-family:Georgia,serif;font-size:23px;margin:0 0 14px">'
 ||line||'</h1><p style="font-size:15px;line-height:1.6">'||detail||'</p><p style="font-size:14px;line-height:1.6">Se precisar de ajuda, responda a este e-mail.</p><p style="color:#74675d;font-size:12px">Pintart Esmalteria</p></div></div></body></html>';
 return jsonb_build_object('sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
   'replyTo',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
   'to',jsonb_build_array(jsonb_build_object('email',c.email)),
   'subject',subject,'textContent',plain,'htmlContent',html,'tags',jsonb_build_array('pintart-notificacao',o.kind),
   'headers',jsonb_build_object('idempotencyKey',o.id::text));
end $function$;
