-- Additional customer-owned profile data, audited balances and private inspirations.
-- No direct table exposure; phone sessions and AAL2 administrative RPCs are checked anew.
create table pintart_private.customer_details(
 client_id text primary key references pintart_core.clients(id) on delete cascade,
 cpf text unique check(cpf is null or cpf ~ '^[0-9]{11}$'),
 emergency_name text not null default '' check(length(emergency_name)<=120),
 emergency_phone text not null default '',
 pending jsonb,
 updated_at timestamptz not null default now()
);
create table pintart_private.customer_balance_events(
 id uuid primary key default gen_random_uuid(),
 client_id text not null references pintart_core.clients(id) on delete restrict,
 amount numeric(12,2) not null check(amount<>0),
 reason text not null check(length(reason) between 1 and 300),
 actor uuid not null,
 created_at timestamptz not null default now()
);
create index customer_balance_events_client on pintart_private.customer_balance_events(client_id,created_at desc);
create table pintart_private.customer_inspiration_uploads(
 id uuid primary key default gen_random_uuid(),
 client_id text not null references pintart_core.clients(id) on delete cascade,
 title text not null check(length(title) between 1 and 120),
 caption text not null default '' check(length(caption)<=500),
 photo bytea not null check(octet_length(photo) between 4 and 150000),
 allow_publish boolean not null default false,
 published boolean not null default false check(not published or allow_publish),
 created_at timestamptz not null default now()
);
create index customer_inspiration_uploads_client on pintart_private.customer_inspiration_uploads(client_id,created_at desc);
create table pintart_private.customer_inspiration_favorites(
 client_id text not null references pintart_core.clients(id) on delete cascade,
 kind text not null check(kind in ('studio','shared')),
 source_id text not null,
 created_at timestamptz not null default now(),
 primary key(client_id,kind,source_id)
);
alter table pintart_private.customer_details enable row level security;
alter table pintart_private.customer_balance_events enable row level security;
alter table pintart_private.customer_inspiration_uploads enable row level security;
alter table pintart_private.customer_inspiration_favorites enable row level security;
revoke all on pintart_private.customer_details,pintart_private.customer_balance_events,pintart_private.customer_inspiration_uploads,pintart_private.customer_inspiration_favorites from public,anon,authenticated;

create function pintart_private.valid_profile_cpf(cpf text) returns boolean
language plpgsql immutable set search_path='' as $$
declare i int; a int:=0; b int:=0;
begin
 if cpf is null or cpf!~'^[0-9]{11}$' or cpf=repeat(left(cpf,1),11) then return false;end if;
 for i in 1..9 loop a:=a+substr(cpf,i,1)::int*(11-i);b:=b+substr(cpf,i,1)::int*(12-i);end loop;
 a:=case when a%11<2 then 0 else 11-a%11 end;
 b:=b+2*a;b:=case when b%11<2 then 0 else 11-b%11 end;
 return substr(cpf,10,1)::int=a and substr(cpf,11,1)::int=b;
end $$;
revoke all on function pintart_private.valid_profile_cpf(text) from public,anon,authenticated;

create function pintart_private.customer_identity_fields(c pintart_core.clients) returns jsonb
language sql stable set search_path='' as $$
 select jsonb_build_object('name',c.name,'phone',coalesce(c.phone,''),'birth',c.birth_date,
 'email',case when c.email like '%@pintart.invalid' then '' else coalesce(c.email,'') end)
$$;
revoke all on function pintart_private.customer_identity_fields(pintart_core.clients) from public,anon,authenticated;

create function pintart_private.customer_balance_summary(cid text) returns jsonb
language sql stable set search_path='' as $$
 with balance as (select coalesce(sum(amount),0) amount from pintart_private.customer_balance_events where client_id=cid),
 overdue as (
 select coalesce(sum(l.amount),0) amount from pintart_core.ledger_entries l
 left join pintart_core.record_shape s on s.collection='ledger' and s.row_id=l.id
 left join pintart_core.appointments a on a.id=l.appointment_id
 where l.entry_type='Entrada' and l.status='Pendente' and l.entry_date<(now() at time zone 'America/Sao_Paulo')::date
 and coalesce(s.extras->>'clientId',a.client_id)=cid)
 select jsonb_build_object('balance',balance.amount,'credit',greatest(balance.amount,0),'manual_debt',greatest(-balance.amount,0),
 'ledger_overdue',overdue.amount,'overdue',overdue.amount+greatest(-balance.amount,0)) from balance,overdue
$$;
revoke all on function pintart_private.customer_balance_summary(text) from public,anon,authenticated;

create function pintart_private.customer_workspace(token text,action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare s pintart_private.phone_portal_session%rowtype; c pintart_core.clients%rowtype; d pintart_private.customer_details%rowtype;
 u pintart_private.customer_inspiration_uploads%rowtype; cid text; admin boolean:=false; out jsonb; ident jsonb; proposed jsonb;
 nm text; ph text; dob date; em text; cpfval text; en text; ep text; amount numeric; why text; raw bytea; ref_kind text; sid text;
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
 if admin and action='admin_balances' then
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
   amount:=(args->>'amount')::numeric;why:=trim(coalesce(args->>'reason',''));
   if amount=0 or length(why) not between 1 and 300 then raise exception 'Informe um valor e motivo.' using errcode='22023';end if;
   keyid:=(args->>'event_id')::uuid;
   if exists(select 1 from pintart_private.customer_balance_events ev where ev.id=keyid and (ev.client_id<>cid or ev.amount<>amount or ev.reason<>why)) then raise exception 'Evento inválido.' using errcode='22023';end if;
   if not exists(select 1 from pintart_private.customer_balance_events where id=keyid) then
    expected:=(args->>'expected_balance')::numeric;
    if expected is distinct from (pintart_private.customer_balance_summary(cid)->>'balance')::numeric then raise exception 'Saldo alterado. Atualize antes de registrar.' using errcode='22023';end if;
    insert into pintart_private.customer_balance_events(id,client_id,amount,reason,actor) values(keyid,cid,amount,why,auth.uid());
   end if;
  end if;
  return pintart_private.customer_balance_summary(cid)||jsonb_build_object('events',coalesce((select jsonb_agg(jsonb_build_object('id',z.id,'amount',z.amount,'reason',z.reason,'created_at',z.created_at) order by z.created_at desc) from (select * from pintart_private.customer_balance_events where client_id=cid order by created_at desc limit 100) z),'[]'::jsonb));
 elsif action='inspirations' then
  return jsonb_build_object(
    'studio',coalesce((select jsonb_agg(jsonb_build_object('id',row_id,'kind','studio','title',left(attributes->>'name',150),'caption',left(attributes->>'desc',2000),'category',left(attributes->>'cat',60),'image',case when attributes->>'image'~'^https://[^[:space:]]+$' then left(attributes->>'image',2000) else '' end) order by ordinal) from pintart_core.flex_records where collection='gallery' and attributes->'active'='true'::jsonb),'[]'::jsonb),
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
end $$;
revoke all on function pintart_private.customer_workspace(text,text,jsonb) from public,anon,authenticated;
grant execute on function pintart_private.customer_workspace(text,text,jsonb) to anon,authenticated;
create function public.pintart_customer_workspace(token text,action text,args jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' as $$select pintart_private.customer_workspace(token,action,args)$$;
revoke all on function public.pintart_customer_workspace(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.pintart_customer_workspace(text,text,jsonb) to anon,authenticated;

-- Exact-time waiting requests remain offers, never uncontrolled bookings.
alter table pintart_private.portal_waitlist add column desired_time time;
CREATE OR REPLACE FUNCTION pintart_private.refresh_waitlist()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare p jsonb; w pintart_private.portal_waitlist%rowtype; q jsonb; dur integer; t time; n integer:=0;
 today date:=(now() at time zone 'America/Sao_Paulo')::date;
 mins integer;
begin
 perform 1 from pintart_private.state_head where id=1 for update;
    select payload into strict p from public.pintart_state where id=1;
 update pintart_private.portal_waitlist set status='Expirada'
   where status in ('Aguardando','Ofertada') and (desired_date<today or (desired_time is not null and desired_date+desired_time<=now() at time zone 'America/Sao_Paulo') or status='Ofertada' and expires_at<=now());
 if not pintart_private.wait_enabled(p) then
   update pintart_private.portal_waitlist set status='Expirada' where status='Ofertada'; return 0;
 end if;
 mins:=least(1440,greatest(5,coalesce((p#>>'{settings,waitMinutes}')::integer,45)));
 for w in select * from pintart_private.portal_waitlist where status in ('Aguardando','Ofertada') order by
     case when p#>'{settings,portalPriority}'='true'::jsonb then
       case when pintart_private.client_recurring(client_id,today+1) then 0 else 1 end
       else 0 end, created_at,id limit 200 for update loop
   if not pintart_private.portal_owner_ok(w.client_id,w.owner_uid) then
     update pintart_private.portal_waitlist set status='Expirada' where id=w.id; continue; end if;
   begin q:=pintart_private.portal_quote(p,w.client_id,w.service_id,w.desired_date);
   exception when invalid_parameter_value then
     update pintart_private.portal_waitlist set status='Expirada' where id=w.id; continue;
   end;
   dur:=(q->>'duration')::integer;
   if w.status='Ofertada' then
     if w.offer_duration<>dur or w.offer_price<>(q->>'price')::numeric or (w.desired_time is not null and w.offer_time<>w.desired_time)
       or not coalesce(pintart_private.portal_slot_available(p,w.desired_date,w.offer_time,dur),false)
       or exists(select 1 from pintart_private.portal_requests r where r.status='Solicitado' and r.appointment_date=w.desired_date
         and tsrange(r.appointment_date+r.start_time,r.appointment_date+r.start_time+r.duration_minutes*interval '1 minute','[)')
          && tsrange(w.desired_date+w.offer_time,w.desired_date+w.offer_time+dur*interval '1 minute','[)'))
       then update pintart_private.portal_waitlist set status='Expirada' where id=w.id; end if;
     continue;
   end if;
   if not pintart_private.priority_allows_new(p,w.client_id,w.desired_date) then continue; end if;
   select x::time into t from generate_series(w.desired_date+coalesce(p#>>'{settings,start}','09:00')::time,
     w.desired_date+coalesce(p#>>'{settings,end}','18:00')::time-dur*interval '1 minute',interval '30 minutes') x
   where (w.desired_time is null or x::time=w.desired_time) and (w.period='any' or w.period='morning' and x::time<'12:00'::time or w.period='afternoon' and x::time>='12:00'::time)
     and pintart_private.portal_slot_available(p,w.desired_date,x::time,dur)
     and not exists(select 1 from pintart_private.portal_waitlist o where o.status='Ofertada' and o.expires_at>now() and o.desired_date=w.desired_date
       and (o.client_id=w.client_id or tsrange(o.desired_date+o.offer_time,o.desired_date+o.offer_time+o.offer_duration*interval '1 minute','[)')
        && tsrange(x,x+dur*interval '1 minute','[)')))
     and not exists(select 1 from pintart_private.portal_requests r where r.status='Solicitado' and r.appointment_date=w.desired_date
       and tsrange(r.appointment_date+r.start_time,r.appointment_date+r.start_time+r.duration_minutes*interval '1 minute','[)') && tsrange(x,x+dur*interval '1 minute','[)'))
   order by x limit 1;
   if t is not null then
     update pintart_private.portal_waitlist set status='Ofertada',offer_time=t,offer_duration=dur,offer_price=(q->>'price')::numeric,
       expires_at=least(now()+make_interval(mins=>mins),(w.desired_date+t) at time zone 'America/Sao_Paulo') where id=w.id;
     n:=n+1;
   end if;
 end loop;
 return n;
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
 if action in ('wait_join','wait_accept','wait_withdraw','cashback_request','cashback_withdraw','admin_decide','admin_wait_refresh') then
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
     select jsonb_build_object('id',w0.id,'service',coalesce(s.name,'Serviço indisponível'),'date',w0.desired_date,'period',w0.period,'desired_time',to_char(w0.desired_time,'HH24:MI'),
       'status',case when w0.status='Ofertada' and (w0.expires_at<=now() or not pintart_private.wait_enabled(p)) then 'Expirada' else w0.status end,
       'offer_time',to_char(w0.offer_time,'HH24:MI'),'offer_price',w0.offer_price,'expires_at',w0.expires_at,'created_at',w0.created_at) x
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
   if action='admin_wait_refresh' then perform pintart_private.refresh_waitlist(); end if;
   select coalesce(jsonb_agg(x order by x->>'created_at'),'[]'::jsonb) into rows from (
     select jsonb_build_object('id',w0.id,'client',coalesce(c.name,'Cadastro indisponível'),'service',coalesce(s.name,'Serviço indisponível'),
       'date',w0.desired_date,'period',w0.period,'desired_time',to_char(w0.desired_time,'HH24:MI'),'status',w0.status,
       'segment',case when pintart_private.client_recurring(w0.client_id,today+1) then 'recurring' else 'new' end,'offer_time',to_char(w0.offer_time,'HH24:MI'),
       'expires_at',w0.expires_at,'created_at',w0.created_at) x
     from pintart_private.portal_waitlist w0 left join pintart_core.clients c on c.id=w0.client_id
       left join pintart_core.services s on s.id=w0.service_id
     where w0.status in ('Aguardando','Ofertada') order by w0.created_at limit 200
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
   q:=pintart_private.portal_quote(p,cid,sid,d);
   if nullif(args->>'desired_time','') is not null then
    if period<>'any' or (args->>'desired_time')!~'^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário desejado inválido.' using errcode='22023';end if;
    wanted:=(args->>'desired_time')::time;
    if d+wanted<=now() at time zone 'America/Sao_Paulo' or wanted<coalesce(p#>>'{settings,start}','09:00')::time
     or d+wanted+(q->>'duration')::int*interval '1 minute'>d+coalesce(p#>>'{settings,end}','18:00')::time
     or mod(extract(epoch from wanted-coalesce(p#>>'{settings,start}','09:00')::time)::int,1800)<>0 then raise exception 'Escolha um horário futuro de atendimento, em intervalos de 30 minutos.' using errcode='22023';end if;
   end if;
   if (select count(*) from pintart_private.portal_waitlist where status in ('Aguardando','Ofertada'))>=200
     or (select count(*) from pintart_private.portal_waitlist where client_id=cid and status in ('Aguardando','Ofertada'))>=3
     or (select count(*) from pintart_private.portal_waitlist where client_id=cid and created_at>now()-interval '24 hours')>=10
     then raise exception 'Limite de inscrições atingido. Aguarde as ofertas.' using errcode='22023'; end if;
   insert into pintart_private.portal_waitlist(owner_uid,client_id,service_id,desired_date,period,desired_time) values(uid,cid,sid,d,period,wanted) returning * into w;
   perform pintart_private.refresh_waitlist();
   select * into w from pintart_private.portal_waitlist where id=w.id;
   return jsonb_build_object('id',w.id,'status',w.status);
 elsif action='wait_accept' then
   if not pintart_private.wait_enabled(p) then raise exception 'Lista de espera fechada.' using errcode='22023'; end if;
   select * into w from pintart_private.portal_waitlist where id=(args->>'id')::uuid and client_id=cid for update;
   if w.id is null or w.status<>'Ofertada' or w.expires_at<=now() then raise exception 'Oferta indisponível ou expirada.' using errcode='22023'; end if;
   q:=pintart_private.portal_quote(p,cid,w.service_id,w.desired_date);
   if (q->>'price')::numeric<>w.offer_price or (q->>'duration')::integer<>w.offer_duration
     or not coalesce(pintart_private.portal_slot_available(p,w.desired_date,w.offer_time,w.offer_duration),false)
     or exists(select 1 from pintart_private.portal_requests r where r.status='Solicitado' and r.appointment_date=w.desired_date
       and tsrange(r.appointment_date+r.start_time,r.appointment_date+r.start_time+r.duration_minutes*interval '1 minute','[)')
        && tsrange(w.desired_date+w.offer_time,w.desired_date+w.offer_time+w.offer_duration*interval '1 minute','[)'))
     then raise exception 'Vaga ou preço mudou. Atualize a lista de espera.' using errcode='22023'; end if;
   base:=pintart_private.portal_dispatch('request',jsonb_build_object('service_id',w.service_id,'date',w.desired_date,'time',to_char(w.offer_time,'HH24:MI'),'price',w.offer_price,'duration',w.offer_duration));
   update pintart_private.portal_waitlist set status='Aceita',request_id=(base->>'id')::uuid where id=w.id;
   return jsonb_build_object('status','Aceita','request_id',base->>'id');
 end if;
 raise exception 'Operação inválida.' using errcode='22023';
end $function$;
