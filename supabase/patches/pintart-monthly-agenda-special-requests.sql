create table if not exists pintart_private.special_schedule_requests (
 id uuid primary key default gen_random_uuid(), client_id text not null references pintart_core.clients(id),
 desired_date date not null, desired_time time not null, message text not null check(length(message) between 3 and 500),
 status text not null default 'Pendente' check(status in ('Pendente','Aprovado','Recusado','Respondido')),
 reply text, created_at timestamptz not null default now(), responded_at timestamptz
);
alter table pintart_private.special_schedule_requests enable row level security;
revoke all on pintart_private.special_schedule_requests from public, anon, authenticated;
create unique index if not exists special_schedule_pending_unique on pintart_private.special_schedule_requests(client_id,desired_date,desired_time) where status='Pendente';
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
  if not (coalesce(cfg->'openMonths','["2026-12"]'::jsonb) ? to_char(d,'YYYY-MM')) then
    raise exception 'Este mês ainda não foi liberado pela profissional. Você pode enviar uma solicitação especial.' using errcode='22023';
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
end $function$
;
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
end $function$
;
CREATE OR REPLACE FUNCTION pintart_private.customer_workspace(token text, action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s pintart_private.phone_portal_session%rowtype; c pintart_core.clients%rowtype; d pintart_private.customer_details%rowtype;
 u pintart_private.customer_inspiration_uploads%rowtype; cid text; admin boolean:=false; out jsonb; ident jsonb; proposed jsonb;
 nm text; ph text; dob date; em text; cpfval text; en text; ep text; delta numeric; why text; raw bytea; ref_kind text; sid text;
 p jsonb; v integer; vals jsonb; keyid uuid; expected numeric;
begin
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>220000 then raise exception 'Dados inválidos.' using errcode='22023';end if;
 if left(coalesce(action,''),6)='admin_' then
  if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
  admin:=true; cid:=args->>'client_id';
 else
  if coalesce(token,'')!~'^[a-f0-9]{64}$' then return jsonb_build_object('session_expired',true);end if;
  select * into s from pintart_private.phone_portal_session where token_hash=sha256(convert_to(token,'UTF8')) for update;
  if not found or s.expires_at<=now() or s.last_used<=now()-interval '30 minutes' or not pintart_private.phone_portal_link_ok(s.client_id,s.user_id,s.revision,s.identity_hash)
  then return jsonb_build_object('session_expired',true);end if;
  cid:=s.client_id;
  update pintart_private.phone_portal_session set last_used=now() where token_hash=s.token_hash;
 end if;
 if cid is not null then select * into c from pintart_core.clients where id=cid;if not found then raise exception 'Cadastro indisponível.' using errcode='22023';end if;end if;
 if action='special_list' and not admin then
  return coalesce((select jsonb_agg(to_jsonb(r)-'client_id' order by r.created_at desc) from pintart_private.special_schedule_requests r where r.client_id=cid),'[]'::jsonb);
 elsif action='special_submit' and not admin then
  if coalesce(args->>'date','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or coalesce(args->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or length(trim(coalesce(args->>'message',''))) not between 3 and 500 then raise exception 'Informe data, horário e motivo do pedido.' using errcode='22023';end if;
  if (args->>'date')::date+(args->>'time')::time <= (now() at time zone 'America/Sao_Paulo') or (args->>'date')::date > (now() at time zone 'America/Sao_Paulo')::date+730 then raise exception 'Escolha um horário futuro nos próximos 24 meses.' using errcode='22023';end if;
  if (select count(*) from pintart_private.special_schedule_requests r where r.client_id=cid and r.status='Pendente')>=10 then raise exception 'Aguarde a resposta aos seus pedidos pendentes.' using errcode='22023';end if;
  insert into pintart_private.special_schedule_requests(client_id,desired_date,desired_time,message) values(cid,(args->>'date')::date,(args->>'time')::time,trim(args->>'message')) on conflict (client_id,desired_date,desired_time) where status='Pendente' do nothing;
  if not found then raise exception 'Já existe um pedido pendente para este horário.' using errcode='22023';end if;
  return jsonb_build_object('ok',true);
 elsif action='admin_special_list' and admin then
  return coalesce((select jsonb_agg(to_jsonb(r)||jsonb_build_object('client',cl.name,'phone',cl.phone) order by (r.status='Pendente') desc,r.created_at desc) from pintart_private.special_schedule_requests r join pintart_core.clients cl on cl.id=r.client_id),'[]'::jsonb);
 elsif action='admin_special_reply' and admin then
  if coalesce(args->>'status','') not in ('Aprovado','Recusado','Respondido') or length(trim(coalesce(args->>'reply',''))) not between 2 and 1000 then raise exception 'Informe uma resposta válida.' using errcode='22023';end if;
  update pintart_private.special_schedule_requests set status=args->>'status',reply=trim(args->>'reply'),responded_at=now() where id=(args->>'id')::uuid and status='Pendente';
  if not found then raise exception 'Pedido já respondido ou não encontrado.' using errcode='22023';end if;
  return jsonb_build_object('ok',true);
 elsif admin and action='admin_balances' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',cl.id,'name',cl.name)||pintart_private.customer_balance_summary(cl.id) order by cl.name) from pintart_core.clients cl),'[]'::jsonb);
 elsif admin and action='admin_pending' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',cl.id,'name',cl.name,'requested_at',det.updated_at) order by det.updated_at) from pintart_private.customer_details det join pintart_core.clients cl on cl.id=det.client_id where det.pending is not null),'[]'::jsonb);
 elsif action in ('profile','admin_profile') then
  if cid is null then raise exception 'Selecione a cliente.' using errcode='22023';end if;
  select * into d from pintart_private.customer_details where client_id=cid;
  return pintart_private.customer_identity_fields(c)||jsonb_build_object('cpf',case when admin then d.cpf when d.cpf is not null then '***.***.***-'||right(d.cpf,2) else null end,
  'emergency_name',coalesce(d.emergency_name,''),'emergency_phone',coalesce(d.emergency_phone,''),'pending',case when admin then d.pending else d.pending->'new' end,
  'financial',pintart_private.customer_balance_summary(cid));
 elsif action in ('profile_save','admin_details_save') then
  if cid is null then raise exception 'Selecione a cliente.' using errcode='22023';end if;
  select * into c from pintart_core.clients where id=cid for update;
  select * into d from pintart_private.customer_details where client_id=cid for update;
  cpfval:=nullif(regexp_replace(coalesce(args->>'cpf',''),'[^0-9]','','g'),'');
  if cpfval is not null and not pintart_private.valid_profile_cpf(cpfval) then raise exception 'CPF inválido.' using errcode='22023';end if;
  if args->>'cpf' is not null and cpfval is null and trim(args->>'cpf')<>'' then raise exception 'CPF inválido.' using errcode='22023';end if;
  en:=trim(coalesce(args->>'emergency_name',''));ep:=trim(coalesce(args->>'emergency_phone',''));
  if ep<>'' then ep:=pintart_private.phone_login_normalize(ep);end if;
  if length(en)>120 or ep is null or ((en='')<>(ep='')) then raise exception 'Informe nome e telefone válidos do contato de emergência (ou deixe ambos vazios).' using errcode='22023';end if;
  if not admin then
   nm:=trim(coalesce(args->>'name',''));ph:=pintart_private.phone_login_normalize(args->>'phone');
   em:=lower(trim(coalesce(args->>'email','')));
   if length(nm) not between 3 and 120 or ph is null or coalesce(args->>'birth','')!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
    or length(em)>254 or (em<>'' and (em!~'^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' or em like '%.invalid')) then raise exception 'Confira nome, telefone, nascimento e e-mail.' using errcode='22023';end if;
   begin dob:=(args->>'birth')::date;exception when others then raise exception 'Data de nascimento inválida.' using errcode='22023';end;
   if dob<date '1900-01-01' or dob>(now() at time zone 'America/Sao_Paulo')::date then raise exception 'Data de nascimento inválida.' using errcode='22023';end if;
   ident:=pintart_private.customer_identity_fields(c);
   proposed:=jsonb_build_object('name',nm,'phone',ph,'birth',dob,'email',em);
   if ident is distinct from proposed then
    if exists(select 1 from pintart_core.clients cl where cl.id<>cid and (cl.phone=ph or (em<>'' and cl.email=em) or (lower(trim(cl.name))=lower(nm) and cl.birth_date=dob)))
     then raise exception 'Não foi possível solicitar os dados. Verifique com o estúdio.' using errcode='22023';end if;
    vals:=jsonb_build_object('base',ident,'new',proposed,'request_id',gen_random_uuid());
   else vals:=null;end if;
  else vals:=d.pending;end if;
  -- A blank CPF on the customer form means retain the masked document. Master may explicitly clear.
  if not admin and cpfval is null then cpfval:=d.cpf;end if;
  begin
   insert into pintart_private.customer_details(client_id,cpf,emergency_name,emergency_phone,pending)
   values(cid,cpfval,en,ep,vals)
   on conflict(client_id) do update set cpf=excluded.cpf,emergency_name=excluded.emergency_name,emergency_phone=excluded.emergency_phone,pending=excluded.pending,updated_at=now();
  exception when unique_violation then raise exception 'Não foi possível salvar o CPF. Verifique com o estúdio.' using errcode='22023';end;
  return jsonb_build_object('ok',true,'pending',vals is not null);
 elsif admin and action in ('admin_approve_profile','admin_reject_profile') then
  if cid is null then raise exception 'Selecione a cliente.' using errcode='22023';end if;
  perform 1 from pintart_private.state_head where id=1 for update;
  select * into c from pintart_core.clients where id=cid;
  select * into d from pintart_private.customer_details where client_id=cid for update;
  if d.pending is null or d.pending->>'request_id' is distinct from args->>'request_id' then raise exception 'Pedido atualizado. Consulte novamente.' using errcode='22023';end if;
  if action='admin_approve_profile' then
   if pintart_private.customer_identity_fields(c) is distinct from d.pending->'base' then raise exception 'Cadastro alterado desde o pedido. Recuse e solicite novo envio.' using errcode='22023';end if;
   proposed:=d.pending->'new';ph:=proposed->>'phone';em:=proposed->>'email';dob:=(proposed->>'birth')::date;nm:=proposed->>'name';
   if exists(select 1 from pintart_core.clients cl where cl.id<>cid and (cl.phone=ph or (em<>'' and cl.email=em) or (lower(trim(cl.name))=lower(nm) and cl.birth_date=dob)))
    or exists(select 1 from auth.users au join pintart_private.admins ad on ad.user_id=au.id where lower(au.email)=em) then raise exception 'Conflito de cadastro. Verifique os dados.' using errcode='22023';end if;
   if em='' then em:=case when c.email like '%@pintart.invalid' then c.email else 'portal-'||cid||'@pintart.invalid' end;end if;
   select payload,version into p,v from public.pintart_state where id=1;
   select jsonb_agg(case when j->>'id'=cid then
    j||jsonb_build_object('name',nm,'phone',ph,'birth',dob,'email',em)
    ||case when c.email is distinct from em then '{"emailNotifications":false,"maintenanceEmailConsent":false}'::jsonb else '{}'::jsonb end
    ||case when c.phone is distinct from ph then '{"consent":false}'::jsonb else '{}'::jsonb end
    else j end order by ord) into vals from jsonb_array_elements(p->'clients') with ordinality x(j,ord);
   out:=pintart_private.admin_state_dispatch('save',jsonb_build_object('version',v,'patch',jsonb_build_object('clients',vals),'remove','[]'::jsonb));
   -- A changed phone/birth invalidates existing sessions via the existing identity fingerprint.
   -- Legacy email links cannot authenticate when their bound email no longer matches the client.
  else out:=jsonb_build_object('ok',true);end if;
  update pintart_private.customer_details set pending=null,updated_at=now() where client_id=cid;
  return out;
 elsif action='overview' then
  return pintart_private.customer_balance_summary(cid)||jsonb_build_object('cashback',c.cashback,'appointments',coalesce((
    select jsonb_agg(jsonb_build_object('id',a.id,'service',sv.name,'date',a.appointment_date,'time',to_char(a.start_time,'HH24:MI'),'price',a.price,'status',a.status) order by a.appointment_date,a.start_time)
    from (select * from pintart_core.appointments where client_id=cid and status in ('Pendente','Confirmado') and appointment_date+start_time>=now() at time zone 'America/Sao_Paulo' order by appointment_date,start_time limit 30) a
    join pintart_core.services sv on sv.id=a.service_id),'[]'::jsonb));
 elsif admin and action in ('admin_balance','admin_balance_add') then
  if cid is null then raise exception 'Selecione a cliente.' using errcode='22023';end if;
  if action='admin_balance_add' then
   perform pg_advisory_xact_lock(hashtextextended('pintart_balance:'||cid,0));
   if coalesce(args->>'amount','')!~'^-?[0-9]{1,8}(\.[0-9]{1,2})?$' then raise exception 'Valor inválido.' using errcode='22023';end if;
   delta:=(args->>'amount')::numeric;why:=trim(coalesce(args->>'reason',''));
   if delta=0 or length(why) not between 1 and 300 then raise exception 'Informe um valor e motivo.' using errcode='22023';end if;
   keyid:=(args->>'event_id')::uuid;
   if exists(select 1 from pintart_private.customer_balance_events ev where ev.id=keyid and (ev.client_id<>cid or ev.amount<>delta or ev.reason<>why)) then raise exception 'Evento inválido.' using errcode='22023';end if;
   if not exists(select 1 from pintart_private.customer_balance_events where id=keyid) then
    expected:=(args->>'expected_balance')::numeric;
    if expected is distinct from (pintart_private.customer_balance_summary(cid)->>'balance')::numeric then raise exception 'Saldo alterado. Atualize antes de registrar.' using errcode='22023';end if;
    insert into pintart_private.customer_balance_events(id,client_id,amount,reason,actor) values(keyid,cid,delta,why,auth.uid());
   end if;
  end if;
  return pintart_private.customer_balance_summary(cid)||jsonb_build_object('events',coalesce((select jsonb_agg(jsonb_build_object('id',z.id,'amount',z.amount,'reason',z.reason,'created_at',z.created_at) order by z.created_at desc) from (select * from pintart_private.customer_balance_events where client_id=cid order by created_at desc limit 100) z),'[]'::jsonb));
 elsif action='inspirations' then
  return jsonb_build_object(
    'studio',coalesce((select jsonb_agg(jsonb_build_object('id',row_id,'kind','studio','title',left(attributes->>'name',150),'caption',left(attributes->>'desc',2000),'category',left(attributes->>'cat',60),'service_id',case when exists(select 1 from pintart_core.services sv where sv.id=attributes->>'serviceId' and sv.active) then attributes->>'serviceId' else null end,'service_example',nullif(attributes->>'serviceId','') is not null and coalesce(attributes->>'galleryRole','')<>'inspiration','image',case when attributes->>'image'~'^https://[^[:space:]]+$' then left(attributes->>'image',2000) else '' end) order by ordinal) from pintart_core.flex_records where collection='gallery' and attributes->'active'='true'::jsonb),'[]'::jsonb),
    'shared',coalesce((select jsonb_agg(jsonb_build_object('id',id,'kind','shared','title',title,'caption',caption) order by created_at desc) from (select * from pintart_private.customer_inspiration_uploads where published order by created_at desc limit 100) z),'[]'::jsonb),
    'uploads',coalesce((select jsonb_agg(jsonb_build_object('id',id,'kind','upload','title',title,'caption',caption,'published',published,'allow_publish',allow_publish) order by created_at desc) from pintart_private.customer_inspiration_uploads where client_id=cid),'[]'::jsonb),
    'favorites',coalesce((select jsonb_agg(jsonb_build_object('id',f.source_id,'kind',f.kind) order by f.created_at desc) from pintart_private.customer_inspiration_favorites f where f.client_id=cid),'[]'::jsonb));
 elsif action='favorite' then
  ref_kind:=args->>'kind';sid:=args->>'id';
  if coalesce(ref_kind,'') not in ('studio','shared') or sid is null or length(sid)>150 then raise exception 'Referência inválida.' using errcode='22023';end if;
  if args->'save'='false'::jsonb then delete from pintart_private.customer_inspiration_favorites f where f.client_id=cid and f.kind=ref_kind and f.source_id=sid;
  else
   if not ((ref_kind='studio' and exists(select 1 from pintart_core.flex_records where collection='gallery' and row_id=sid and attributes->'active'='true'::jsonb))
    or (ref_kind='shared' and exists(select 1 from pintart_private.customer_inspiration_uploads where id::text=sid and published))) then raise exception 'Referência indisponível.' using errcode='22023';end if;
   if (select count(*) from pintart_private.customer_inspiration_favorites where client_id=cid)>=100 then raise exception 'Limite de 100 referências salvas.' using errcode='22023';end if;
   insert into pintart_private.customer_inspiration_favorites(client_id,kind,source_id) values(cid,ref_kind,sid) on conflict do nothing;
  end if;
  return jsonb_build_object('ok',true);
 elsif action='upload' then
  nm:=trim(coalesce(args->>'title',''));why:=trim(coalesce(args->>'caption',''));
  if length(nm) not between 1 and 120 or length(why)>500 or coalesce(args->>'photo','')!~'^[A-Za-z0-9+/=]+$' then raise exception 'Foto ou descrição inválida.' using errcode='22023';end if;
  begin raw:=decode(args->>'photo','base64');exception when others then raise exception 'Foto inválida.' using errcode='22023';end;
  if octet_length(raw) not between 4 and 150000 or substring(raw from 1 for 3)<>decode('ffd8ff','hex') or substring(raw from octet_length(raw)-1 for 2)<>decode('ffd9','hex') then raise exception 'Envie uma imagem JPEG de até 150 KB.' using errcode='22023';end if;
  perform pg_advisory_xact_lock(hashtextextended('pintart_private_inspiration_quota',0));
  if (select count(*) from pintart_private.customer_inspiration_uploads where client_id=cid)>=12 or (select coalesce(sum(octet_length(photo)),0) from pintart_private.customer_inspiration_uploads)+octet_length(raw)>40000000
  then raise exception 'Limite de fotos atingido. Exclua uma foto antes de continuar.' using errcode='22023';end if;
  insert into pintart_private.customer_inspiration_uploads(client_id,title,caption,photo,allow_publish) values(cid,nm,why,raw,coalesce(args->'allow_publish'='true'::jsonb,false));
  return jsonb_build_object('ok',true);
 elsif action in ('image','admin_image') then
  select * into u from pintart_private.customer_inspiration_uploads where id::text=args->>'id' and (admin or client_id=cid or published);
  if not found then raise exception 'Imagem indisponível.' using errcode='22023';end if;
  return jsonb_build_object('photo',replace(encode(u.photo,'base64'),E'\n',''));
 elsif action='delete_upload' then
  delete from pintart_private.customer_inspiration_favorites where kind='shared' and source_id=args->>'id' and exists(select 1 from pintart_private.customer_inspiration_uploads where id::text=args->>'id' and client_id=cid);
  delete from pintart_private.customer_inspiration_uploads where id::text=args->>'id' and client_id=cid;
  if not found then raise exception 'Imagem indisponível.' using errcode='22023';end if;return jsonb_build_object('ok',true);
 elsif admin and action='admin_inspirations' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',u0.id,'client',cl.name,'title',u0.title,'caption',u0.caption,'allow_publish',u0.allow_publish,'published',u0.published,'created_at',u0.created_at) order by u0.created_at desc)
   from (select * from pintart_private.customer_inspiration_uploads where cid is null or client_id=cid order by created_at desc limit 200) u0 join pintart_core.clients cl on cl.id=u0.client_id),'[]'::jsonb);
 elsif admin and action='admin_publish' then
  select * into u from pintart_private.customer_inspiration_uploads where id::text=args->>'id' for update;
  if not found or (args->'publish'='true'::jsonb and not u.allow_publish) then raise exception 'Imagem indisponível ou sem autorização para publicar.' using errcode='22023';end if;
  update pintart_private.customer_inspiration_uploads set published=coalesce(args->'publish'='true'::jsonb,false) where id=u.id;
  return jsonb_build_object('ok',true);
 end if;
 raise exception 'Operação inválida.' using errcode='22023';
end $function$
;
