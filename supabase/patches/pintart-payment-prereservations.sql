-- Mandatory payment pre-reservations. Additive schema; no deletion of records.
begin;
alter table pintart_private.portal_requests
 add column if not exists payment_percent integer,
 add column if not exists payment_amount numeric(12,2),
 add column if not exists payment_new_extension boolean,
 add column if not exists payment_claimed_at timestamptz,
 add column if not exists payment_expires_at timestamptz;
create index if not exists portal_requests_payment_expiry on pintart_private.portal_requests(payment_expires_at) where status='Solicitado' and payment_expires_at is not null;
create or replace function pintart_private.booking_payment_policy(p jsonb,cid text,sid text)
returns jsonb language plpgsql stable set search_path to '' as $$
declare c jsonb; sv pintart_core.services%rowtype; flag text; pct integer; extension boolean;
begin
 select j into c from jsonb_array_elements(p->'clients') j where j->>'id'=cid;
 select * into sv from pintart_core.services where id=sid;
 flag:=case when c->>'paymentFlag' in ('green','yellow','red') then c->>'paymentFlag' when coalesce((c->>'noshow')::integer,0)>0 then 'red' else 'green' end;
 pct:=case when flag='green' then 0 when coalesce(c->>'paymentAdvancePercent','') ~ '^[0-9]{1,3}$' and (c->>'paymentAdvancePercent')::int between 1 and 100 then (c->>'paymentAdvancePercent')::int when flag='yellow' then 50 else 100 end;
 extension:=coalesce(lower(trim(sv.category))='alongamento' and sv.maximum_days=0 and lower(trim(sv.name)) ~ '^alongamento([[:space:]]|$)',false);
 return jsonb_build_object('percent',greatest(pct,case when extension then 50 else 0 end),'new_extension',extension);
end $$;
create or replace function pintart_private.expire_payment_reservations()
returns integer language plpgsql set search_path to '' as $$
declare n integer;
begin
 perform 1 from pintart_private.state_head where id=1 for update;
 update pintart_private.portal_requests set status='Cancelado',decided_at=now()
 where status='Solicitado' and payment_expires_at is not null and payment_expires_at<=now();
 get diagnostics n=row_count;return n;
end $$;
create or replace function pintart_private.payment_request_info(r pintart_private.portal_requests)
returns jsonb language sql stable set search_path to '' as $$
 select case when r.payment_amount is null then '{}'::jsonb else jsonb_build_object(
 'payment_required',true,'payment_amount',r.payment_amount,'payment_percent',r.payment_percent,
 'payment_claimed',r.payment_claimed_at is not null,'payment_expires_at',r.payment_expires_at,
 'payment_confirmation_hours',case when r.payment_new_extension then 48 else null end) end
$$;
-- Permissions stay inside the existing authenticated portal routing.
revoke all on function pintart_private.booking_payment_policy(jsonb,text,text),pintart_private.expire_payment_reservations(),pintart_private.payment_request_info(pintart_private.portal_requests) from public,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION pintart_private.portal_automatic_ok(p jsonb, cid text, sid text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select (pintart_private.portal_approval_mode(p,sid)='automatic' or
   (pintart_private.portal_approval_mode(p,sid)='new' and exists(select 1 from pintart_core.appointments where client_id=cid and status='Concluído')))
   and (pintart_private.booking_payment_policy(p,cid,sid)->>'percent')::integer=0
$function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_auto_confirm(rid uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare r pintart_private.portal_requests%rowtype; prior jsonb; p jsonb; q jsonb; v integer; cid text; uid uuid; aid text; payment_policy jsonb; pct integer; amount numeric; new_extension boolean; deadline timestamptz;
begin
 cid:=pintart_private.portal_identity();uid:=auth.uid();
 if cid is null or uid is null then raise exception 'Acesso negado.' using errcode='42501';end if;
 -- The existing phone/auth gateway and canonical state lock remain authoritative.
 perform 1 from pintart_private.state_head where id=1 for update;
 select * into r from pintart_private.portal_requests where id=rid and client_id=cid and owner_uid=uid and status='Solicitado' for update;
 if not found then return null;end if;
 select payload,version into strict prior,v from public.pintart_state where id=1;
 payment_policy:=pintart_private.booking_payment_policy(prior,cid,r.service_id);
 pct:=(payment_policy->>'percent')::integer;
 new_extension:=(payment_policy->>'new_extension')::boolean;
 if pct>0 then
  if not pintart_private.portal_pix_config(prior) then raise exception 'Pix do estúdio indisponível. Entre em contato antes de reservar.' using errcode='22023';end if;
  amount:=round(r.price*pct/100,2);
  if amount<=0 then raise exception 'Valor de pagamento antecipado inválido. Consulte o estúdio.' using errcode='22023';end if;
  deadline:=least(now()+interval '15 minutes',(r.appointment_date+r.start_time) at time zone 'America/Sao_Paulo');
  update pintart_private.portal_requests set payment_percent=pct,payment_amount=amount,payment_new_extension=new_extension,payment_expires_at=deadline where id=rid returning * into r;
  return jsonb_build_object('id',rid,'status','Solicitado','confirmed',false)||pintart_private.payment_request_info(r);
 end if;
 if not pintart_private.portal_automatic_ok(prior,cid,r.service_id) or not pintart_private.portal_owner_ok(cid,uid) then return null;end if;
 -- Do not displace previously submitted requests or a different customer's offered slot.
 if exists(select 1 from pintart_private.portal_requests o where o.id<>r.id and o.status='Solicitado' and o.appointment_date=r.appointment_date
   and tsrange(o.appointment_date+o.start_time,o.appointment_date+o.start_time+o.duration_minutes*interval '1 minute','[)') &&
   tsrange(r.appointment_date+r.start_time,r.appointment_date+r.start_time+r.duration_minutes*interval '1 minute','[)'))
 or exists(select 1 from pintart_private.portal_waitlist w cross join lateral unnest(case when cardinality(w.offer_times)>0 then w.offer_times else array[to_char(w.offer_time,'HH24:MI')] end) z(ot)
   where w.client_id<>cid and w.status='Ofertada' and w.expires_at>now() and coalesce(w.offer_date,w.desired_date)=r.appointment_date
    and tsrange(r.appointment_date+z.ot::time,r.appointment_date+z.ot::time+w.offer_duration*interval '1 minute','[)') &&
    tsrange(r.appointment_date+r.start_time,r.appointment_date+r.start_time+r.duration_minutes*interval '1 minute','[)')) then return null;end if;
 q:=pintart_private.portal_quote_addons(prior,cid,r.service_id,r.appointment_date,r.addons);
 if (q->>'price')::numeric<>r.price or (q->>'duration')::int<>r.duration_minutes or q->'addons' is distinct from r.addons or
 not coalesce(pintart_private.portal_slot_available(prior,r.appointment_date,r.start_time,r.duration_minutes),false) then return null;end if;
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from prior or
 (select source_version from pintart_core.sync_cursor where id=1) is distinct from v then
  raise exception 'Dados relacionais inconsistentes.' using errcode='23514';end if;
 -- Purpose-limited append: no user-provided payload, no role elevation, no existing
 -- appointment changes, no financial, signal, cashback or settings changes.
 aid:=gen_random_uuid()::text;
 p:=jsonb_set(prior,'{appointments}',prior->'appointments'||jsonb_build_array(jsonb_build_object(
  'id',aid,'client',cid,'service',r.service_id,'date',r.appointment_date,'time',to_char(r.start_time,'HH24:MI'),
  'duration',r.duration_minutes,'price',r.price,'status','Confirmado','extras',0,
  'notes','Agendamento automático do portal'||case when r.inspiration_title is not null then ' · Inspiração: '||r.inspiration_title else '' end,
  'inspiration',coalesce(r.inspiration_id,''),'addons',r.addons,'reminderText',r.reminder_text)));
 if octet_length(p::text)>4000000 then raise exception 'Limite de dados atingido.' using errcode='23514';end if;
 perform pintart_private.validate_payload(p,prior);
 perform pintart_private.validate_care_payload(p,prior);
 perform pintart_private.validate_phone_format(p,prior);
 perform pintart_private.validate_recurring_metadata(p,prior);
 perform pintart_private.validate_finance_transition(p,prior);
 perform pintart_private.validate_fiscal(p);
 perform pintart_private.validate_directory(p,prior);
 perform pintart_private.validate_stock_packages(p,prior);
 insert into pintart_private.state_backup(id,version,payload,original_updated_at,original_updated_by,captured_at)
  select 1,v,prior,updated_at,updated_by,now() from pintart_private.state_head where id=1
  on conflict(id) do update set version=excluded.version,payload=excluded.payload,original_updated_at=excluded.original_updated_at,
   original_updated_by=excluded.original_updated_by,captured_at=excluded.captured_at;
 perform pintart_core.sync_state(p,v+1);
 -- Financial ledger is unchanged; do not invoke the admin-only Pix write path.
 perform pintart_core.sync_document_metadata(p);
 perform pintart_private.enqueue_care(p,prior);
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from p then
  raise exception 'Falha de integridade relacional.' using errcode='23514';end if;
 update pintart_private.state_head set version=v+1,updated_at=now(),updated_by=(select id from auth.users where id=uid) where id=1 and version=v;
 if not found then raise exception 'Agenda desatualizada.' using errcode='40001';end if;
 insert into pintart_private.audit(version,actor) values(v+1,uid);
 update pintart_private.portal_requests set status='Aprovado',appointment_id=aid,decided_at=now(),decided_by=uid where id=rid;
 return jsonb_build_object('id',rid,'status','Aprovado','appointment_id',aid,'confirmed',true,'awaiting_signal',false);
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_dispatch(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid := (select auth.uid()); cid text; p jsonb; v integer; d date; t time; sid text;
  quote jsonb; duration integer; price numeric; payment_policy jsonb; req pintart_private.portal_requests%rowtype; result jsonb;
  appt_id text; ref text; ref_title text; auto_result jsonb; required_amount numeric := 0; bank_ref text; credit_date date; admin_action boolean := action in ('admin_list','admin_decide');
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
  if action in ('request','admin_decide','cancel','deposit_details','deposit_claim') then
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
  if action in ('deposit_details','deposit_claim') then
    if admin_action then raise exception 'Acesso negado.' using errcode='42501';end if;
    select * into req from pintart_private.portal_requests r where r.id=(args->>'id')::uuid and r.client_id=cid and r.owner_uid=uid and r.status='Solicitado' and r.payment_amount>0 for update;
    if not found or (req.payment_expires_at is not null and req.payment_expires_at<=now()) then raise exception 'Pré-reserva indisponível ou expirada. Se já pagou, fale com o estúdio.' using errcode='22023';end if;
    if action='deposit_claim' then
      if req.payment_claimed_at is null then
        update pintart_private.portal_requests set payment_claimed_at=now(),payment_expires_at=case when payment_new_extension then least(now()+interval '48 hours',(appointment_date+start_time) at time zone 'America/Sao_Paulo') else null end where id=req.id returning * into req;
        insert into pintart_private.portal_activity(client_id,kind,title,message) values(cid,'portal_requests','Pix informado','Pagamento antecipado informado. Confira o extrato antes de aprovar a pré-reserva.');
      end if;
      return jsonb_build_object('id',req.id,'status',req.status)||pintart_private.payment_request_info(req);
    end if;
    if not pintart_private.portal_pix_config(p) then raise exception 'Pix indisponível. Consulte o estúdio.' using errcode='22023';end if;
    return jsonb_build_object('id',req.id,'amount',req.payment_amount,'pixKey',p#>>'{settings,pix}','name',p#>>'{settings,pixName}','city',p#>>'{settings,pixCity}')||pintart_private.payment_request_info(req);
  elsif action='catalog' then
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
        (select jsonb_build_object('id',r.id,'service',r.service_name,'date',r.appointment_date,'time',to_char(r.start_time,'HH24:MI'),'price',r.price,'status',r.status,'addons',coalesce((select jsonb_agg(z-array['recipe','kit']) from jsonb_array_elements(r.addons) z),'[]'::jsonb),'created_at',r.created_at)||pintart_private.payment_request_info(r) x
         from pintart_private.portal_requests r where r.client_id=cid order by r.created_at desc limit 100) q),'[]'::jsonb));
  elsif action in ('slots','request') then
    if action='request' and pintart_private.online_booking_blocked(p,cid) then raise exception 'Horário indisponível. Atualize as vagas.' using errcode='22023';end if;
    sid:=args->>'service_id'; d:=(args->>'date')::date;
    quote:=pintart_private.portal_quote_addons(p,cid,sid,d,args->'addons');
    duration:=(quote->>'duration')::integer; price:=(quote->>'price')::numeric;
    if action='slots' then
      if pintart_private.online_booking_blocked(p,cid) then return (quote-'addons')||jsonb_build_object('slots','[]'::jsonb);end if;
      if not pintart_private.priority_allows_new(p,cid,d) then
        return (quote-'addons')||jsonb_build_object('slots','[]'::jsonb,'priority_limited',true,'release_date',d-pintart_private.priority_release_days(p));
      end if;
      select coalesce(jsonb_agg(to_char(x,'HH24:MI') order by x),'[]'::jsonb) into result
      from pintart_private.work_slot_starts(p,d,duration) x
      where pintart_private.portal_slot_bookable(p,cid,d,x::time,duration);
      payment_policy:=pintart_private.booking_payment_policy(p,cid,sid);
      return (quote-'addons')||jsonb_build_object('slots',result,'payment_percent',(payment_policy->>'percent')::integer,'payment_amount',round(price*(payment_policy->>'percent')::numeric/100,2));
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
      where r.id=(args->>'id')::uuid and r.client_id=cid and r.status='Solicitado' and r.payment_claimed_at is null;
    if not found then raise exception 'Solicitação não encontrada ou já finalizada.' using errcode='22023'; end if;
    return jsonb_build_object('status','Cancelado');
  elsif action='admin_list' then
    return coalesce((select jsonb_agg(x order by x->>'date',x->>'time') from
      (select jsonb_build_object('id',r.id,'client',coalesce(c.name,'Cadastro indisponível'),'service',r.service_name,'date',r.appointment_date,'time',to_char(r.start_time,'HH24:MI'),
        'duration',r.duration_minutes,'price',r.price,'status',r.status,'inspiration_title',r.inspiration_title,'addons',r.addons,'reminder_text',r.reminder_text,'requires_review',coalesce(r.payment_amount>0,false))||pintart_private.payment_request_info(r) x
       from pintart_private.portal_requests r left join pintart_core.clients c on c.id=r.client_id where r.status='Solicitado'
       order by r.appointment_date,r.start_time limit 100) q),'[]'::jsonb);
  elsif action='admin_decide' then
    if args->>'decision' not in ('approve','reject') or args->>'decision' is null then raise exception 'Decisão inválida.' using errcode='22023'; end if;
    select * into req from pintart_private.portal_requests r where r.id=(args->>'id')::uuid and r.status='Solicitado' for update;
    if not found then raise exception 'Solicitação já finalizada.' using errcode='22023'; end if;
    if req.payment_amount is not null and req.payment_expires_at is not null and req.payment_expires_at<=now() then raise exception 'Pré-reserva expirada. Confira eventual Pix antes de tratar o caso.' using errcode='22023';end if;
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
    if req.payment_amount is not null then
      if req.payment_claimed_at is null or args->'payment_confirmed' is distinct from 'true'::jsonb then raise exception 'A cliente precisa informar o Pix e o estúdio conferir o extrato.' using errcode='22023';end if;
      bank_ref:=upper(trim(coalesce(args->>'bank_reference','')));
      if bank_ref !~ '^[A-Z0-9_-]{8,80}$' then raise exception 'Informe a referência bancária do Pix (8 a 80 caracteres).' using errcode='22023';end if;
      if not pintart_private.valid_date(args->>'credit_date') then raise exception 'Informe a data do crédito.' using errcode='22023';end if;
      credit_date:=(args->>'credit_date')::date;
      if credit_date>(now() at time zone 'America/Sao_Paulo')::date then raise exception 'Data de crédito futura.' using errcode='22023';end if;
      required_amount:=req.payment_amount;
    elsif (pintart_private.booking_payment_policy(p,req.client_id,req.service_id)->>'percent')::int>0 then
      raise exception 'Solicitação anterior à política de Pix. Oriente a cliente a fazer nova reserva com pagamento antecipado.' using errcode='22023';
    end if;
    appt_id:=gen_random_uuid()::text;
    p:=jsonb_set(p,'{appointments}',(p->'appointments')||jsonb_build_array(jsonb_build_object(
      'id',appt_id,'client',req.client_id,'service',req.service_id,'date',req.appointment_date,
      'time',to_char(req.start_time,'HH24:MI'),'duration',duration,'price',price,'status',case when required_amount>0 then 'Pendente' else 'Confirmado' end,
      'extras',0,'notes','Solicitação do portal'||case when req.inspiration_title is not null then ' · Inspiração: '||req.inspiration_title else '' end,'inspiration',coalesce(req.inspiration_id,''),'addons',req.addons,'reminderText',req.reminder_text)||case when required_amount>0 then jsonb_build_object('portalSignalRequired',required_amount) else '{}'::jsonb end));
    update public.pintart_state set payload=p,version=v+1 where id=1 and version=v;
    if not found then raise exception 'Painel desatualizado.' using errcode='40001'; end if;
    if required_amount>0 then
      -- First write created a pending canonical appointment. Record verified receipt and confirm
      -- in the same transaction, using the existing immutable Pix ledger validation.
      select payload into strict p from public.pintart_state where id=1;
      p:=jsonb_set(p,'{ledger}',p->'ledger'||jsonb_build_array(jsonb_build_object('id',gen_random_uuid()::text,'date',credit_date,'type','Entrada','desc','Sinal Pix: '||req.service_name,'cat','Sinal de atendimento','amount',required_amount,'status','Pago','method','Pix','pixAdvanceFor',appt_id,'pixBankRef',bank_ref)));
      p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=appt_id then j||'{"status":"Confirmado"}'::jsonb else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality as z(j,ord)));
      update public.pintart_state set payload=p,version=v+2 where id=1 and version=v+1;
      if not found then raise exception 'Painel desatualizado.' using errcode='40001';end if;
    end if;
    update pintart_private.portal_requests set status='Aprovado',appointment_id=appt_id,decided_at=now(),decided_by=uid where id=req.id;
    return jsonb_build_object('status','Aprovado','appointment_id',appt_id,'awaiting_signal',false);
  end if;
  raise exception 'Operação inválida.' using errcode='22023';
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_gateway(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare cid text; result jsonb; p jsonb; d date; sid text; reqs jsonb; revised jsonb; t jsonb; alt text; deadline jsonb; sv pintart_core.services%rowtype; cl pintart_core.clients%rowtype;
begin
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>12000 then raise exception 'Dados inválidos.' using errcode='22023';end if;
 if action in ('catalog','mine','slots','request','wait_join','wait_accept','admin_list','admin_decide','admin_waitlist','admin_wait_refresh','deposit_details','deposit_claim','cancel','change_slots','change_request') then
  -- Authenticate before the expiry writer and use the same scheduling lock.
  if action like 'admin_%' then
   if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Acesso administrativo obrigatório.' using errcode='42501';end if;
  elsif pintart_private.portal_identity() is null then raise exception 'Acesso negado.' using errcode='42501';end if;
  perform pintart_private.expire_payment_reservations();
 end if;
 if action='admin_events' then
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
 return coalesce((select jsonb_agg(x order by x->>'created_at' desc) from (select jsonb_build_object('id',e.id,'client',coalesce(c.name,'Cliente'),'client_id',e.client_id,'title',e.title,'message',e.message,'created_at',e.created_at) x from pintart_private.portal_activity e left join pintart_core.clients c on c.id=e.client_id order by e.created_at desc limit 250) z),'[]'::jsonb);
 end if;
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
  if action in ('request','wait_accept','change_request') and (action<>'change_request' or args->>'kind'='reschedule') then
   select payload into strict p from public.pintart_state where id=1;
   if pintart_private.online_booking_blocked(p,cid) then
    if action='wait_accept' then raise exception 'Oferta indisponível ou expirada.' using errcode='22023';end if;
    if action='change_request' then raise exception 'Novo horário indisponível.' using errcode='22023';end if;
    raise exception 'Horário indisponível. Atualize as vagas.' using errcode='22023';
   end if;
  end if;
  reqs:=pintart_private.portal_requirements(cid);
  if action='requirements' then return reqs;end if;
  if action='accept_requirements' then
   perform pintart_private.portal_accept_items(cid,reqs,args->'accepted');return jsonb_build_object('ok',true);
  end if;
  if jsonb_array_length(reqs)>0 then raise exception 'Leia e confirme os termos e comunicados atualizados antes de agendar.' using errcode='22023';end if;
 end if;
 if action in ('slots','request','wait_join') and nullif(args->>'inspiration_id','') is not null then select payload into p from public.pintart_state where id=1;perform pintart_private.require_inspiration_addons(p,args);end if;
 if action in ('slots','request','wait_accept') then perform pintart_private.refresh_waitlist();end if;
 if action in ('slots','request') then
  d:=(args->>'date')::date;sid:=args->>'service_id';
  select payload into p from public.pintart_state where id=1;
  -- Return a deadline decision before a quote can fail on a shorter maintenance tier.
  if action='slots' then
   select * into sv from pintart_core.services where id=sid and active and pintart_private.portal_category_visible(p,sid);
   select * into cl from pintart_core.clients where id=cid;
   if sv.id is not null and cl.id is not null and pintart_private.service_item(p,sid)->'addonOnly' is distinct from 'true'::jsonb
      and sv.maximum_days>0 and cl.last_visit is not null and d>cl.last_visit+sv.maximum_days then
    deadline:=jsonb_build_object('elapsed_days',d-cl.last_visit,'maximum_days',sv.maximum_days,'last_valid_date',cl.last_visit+sv.maximum_days);
    alt:=pintart_private.maintenance_replacement_id(p,sid,d-cl.last_visit);
    if alt is not null and exists(select 1 from pintart_core.services a where a.id=alt and a.active and a.maximum_days>=d-cl.last_visit and pintart_private.portal_category_visible(p,a.id)) then
     begin
      t:=pintart_private.portal_quote(p,cid,alt,d);
      deadline:=deadline||jsonb_build_object('replacement',jsonb_build_object('id',alt,'name',t->>'name','price',t->'price','duration',t->'duration'));
     exception when sqlstate '22023' then
      -- The candidate must also satisfy the existing online booking rules.
      null;
     end;
    end if;
    return jsonb_build_object('maintenance_deadline',deadline,'replacement',deadline->'replacement','slots','[]'::jsonb);
   end if;
  end if;
  revised:=pintart_private.portal_price_item(sid,d);
  if action='request' and revised is not null and not exists(select 1 from pintart_private.portal_acknowledgments a where a.client_id=cid and a.kind='price' and a.subject_id=revised->>'id' and a.version=revised->>'version') then
   if args->>'price_ack' is distinct from revised->>'version' then raise exception 'Confirme a ciência do reajuste programado antes de solicitar o horário.' using errcode='22023';end if;
   insert into pintart_private.portal_acknowledgments(client_id,kind,subject_id,version,content) values(cid,'price',revised->>'id',revised->>'version',revised) on conflict(client_id,kind,subject_id,version) do nothing;
  end if;
 end if;
 result:=pintart_private.portal_loyalty_wait(action,args);
 if action='catalog' then select payload into p from public.pintart_state where id=1; return result||jsonb_build_object('content',pintart_private.portal_content(),'open_months',coalesce(p#>'{settings,openMonths}','["2026-12"]'::jsonb));end if;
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

CREATE OR REPLACE FUNCTION pintart_private.pintart_phone_portal(token text, action text, args jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s pintart_private.phone_portal_session%rowtype;
 old_sub text:=coalesce(current_setting('request.jwt.claim.sub',true),'');
 old_claims text:=coalesce(current_setting('request.jwt.claims',true),'');
 old_phone_hash text:=coalesce(current_setting('pintart.phone_session_hash',true),'');
 result jsonb;
begin
 if coalesce(token,'')!~ '^[a-f0-9]{64}$' then return jsonb_build_object('session_expired',true); end if;
 select * into s from pintart_private.phone_portal_session where token_hash=sha256(convert_to(token,'UTF8')) for update;
 if not found then return jsonb_build_object('session_expired',true); end if;
 if action='logout' then delete from pintart_private.phone_portal_session where token_hash=s.token_hash; return jsonb_build_object('ok',true); end if;
 if s.expires_at<=now() or s.last_used<now()-interval '30 minutes'
 or not pintart_private.phone_portal_link_ok(s.client_id,s.user_id,s.revision,s.identity_hash) then
   delete from pintart_private.phone_portal_session where token_hash=s.token_hash;
   return jsonb_build_object('session_expired',true); end if;
 if action is null or action not in ('catalog','mine','requirements','accept_requirements','product_event','slots','request','cancel','change_slots','change_request','withdraw_change','pix_details','deposit_details','deposit_claim','wait_join','wait_accept','wait_withdraw','cashback_request','cashback_withdraw')
 or jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>10000 then
   raise exception 'Operação inválida.' using errcode='22023'; end if;
 update pintart_private.phone_portal_session set last_used=now() where token_hash=s.token_hash;
 perform set_config('pintart.phone_session_hash',encode(s.token_hash,'hex'),true);
 perform set_config('request.jwt.claim.sub',s.user_id::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',s.user_id,'role','authenticated','aal','aal1')::text,true);
 if pintart_private.portal_identity() is distinct from s.client_id then raise exception 'Acesso negado.' using errcode='42501'; end if;
 result:=pintart_private.portal_gateway(action,args);
 perform set_config('pintart.phone_session_hash',old_phone_hash,true);
 perform set_config('request.jwt.claim.sub',old_sub,true);
 perform set_config('request.jwt.claims',old_claims,true);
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
       'status',case when w0.status='Ofertada' and (w0.expires_at<=now() or pintart_private.online_booking_blocked(p,cid) or not pintart_private.wait_enabled(p)) then 'Expirada' else w0.status end,
       'addons',w0.addons,'desired_times',to_jsonb(w0.desired_times),'offer_times',case when pintart_private.online_booking_blocked(p,cid) and w0.status='Ofertada' then '[]'::jsonb else to_jsonb(w0.offer_times) end,'manual',w0.offered_by is not null,'request_id',w0.request_id,'offer_time',case when pintart_private.online_booking_blocked(p,cid) and w0.status='Ofertada' then null else to_char(w0.offer_time,'HH24:MI') end,'offer_price',w0.offer_price,'expires_at',w0.expires_at,'created_at',w0.created_at) x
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
   if pintart_private.online_booking_blocked(p,cid) then raise exception 'Oferta indisponível ou expirada.' using errcode='22023';end if;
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
   return jsonb_build_object('status','Aceita','request_id',base->>'id','confirmed',coalesce((base->>'confirmed')::boolean,false),'awaiting_signal',coalesce((base->>'awaiting_signal')::boolean,false))||(base-array['id','status','confirmed','awaiting_signal']);
 end if;
 raise exception 'Operação inválida.' using errcode='22023';
end $function$;

-- Cron is only a convenience; every availability lookup also expires holds under a lock.
do $$ begin
 if exists(select 1 from pg_extension where extname='pg_cron') then
  perform cron.schedule('pintart-payment-expiry','* * * * *','select pintart_private.expire_payment_reservations()');
 end if;
end $$;
commit;
