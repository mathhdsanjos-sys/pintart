-- Phone-only customer identities are separate from Supabase Auth administration.
create table pintart_private.phone_identities(
 client_id text primary key references pintart_core.clients(id) on delete cascade,
 owner_uid uuid not null unique default gen_random_uuid(),
 enabled boolean not null default true,
 revision integer not null default 1 check(revision>0),
 created_at timestamptz not null default now()
);
alter table pintart_private.phone_identities enable row level security;
revoke all on pintart_private.phone_identities from public,anon,authenticated;
create table pintart_private.phone_signup_attempt(
 id bigint generated always as identity primary key,
 phone_hash bytea not null,
 created_at timestamptz not null default now()
);
create index pintart_signup_phone_time on pintart_private.phone_signup_attempt(phone_hash,created_at);
create index pintart_signup_time on pintart_private.phone_signup_attempt(created_at);
alter table pintart_private.phone_signup_attempt enable row level security;
revoke all on pintart_private.phone_signup_attempt from public,anon,authenticated;
revoke all on sequence pintart_private.phone_signup_attempt_id_seq from public,anon,authenticated;

create function pintart_private.phone_identity_enabled(cid text) returns boolean
language sql stable set search_path='' as $$
 select exists(select 1 from pintart_core.clients c where c.id=cid and c.phone is not null and c.birth_date is not null)
 and not exists(select 1 from pintart_private.customer_access b where b.client_id=cid and not b.enabled)
 and not exists(select 1 from pintart_private.phone_identities i where i.client_id=cid and not i.enabled)
$$;
revoke all on function pintart_private.phone_identity_enabled(text) from public,anon,authenticated;
create function pintart_private.portal_owner_ok(cid text, uid uuid) returns boolean
language sql stable set search_path='' as $$
 select pintart_private.phone_identity_enabled(cid) and
 (exists(select 1 from pintart_private.phone_identities i where i.client_id=cid and i.owner_uid=uid and i.enabled)
 or exists(select 1 from auth.users u join pintart_core.clients c on c.id=cid and c.email=lower(trim(u.email))
 where u.id=uid and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<now())
 and not exists(select 1 from pintart_private.admins ad where ad.user_id=u.id)))
 or (not exists(select 1 from pintart_private.phone_identities i where i.client_id=cid and not i.enabled)
 and not exists(select 1 from pintart_private.customer_access b where b.client_id=cid and not b.enabled)
 and exists(select 1 from auth.users u join pintart_core.clients c on c.id=cid and c.email=lower(trim(u.email))
 where u.id=uid and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<now())
 and not exists(select 1 from pintart_private.admins ad where ad.user_id=u.id)))
$$;
revoke all on function pintart_private.portal_owner_ok(text,uuid) from public,anon,authenticated;

CREATE OR REPLACE FUNCTION pintart_private.phone_portal_link_ok(cid text, uid uuid, rev integer, fingerprint bytea)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select pintart_private.phone_identity_enabled(cid) and (exists(select 1 from pintart_core.clients c join pintart_private.customer_access b on b.client_id=c.id
 join auth.users u on u.id=b.user_id and lower(trim(u.email))=c.email
 where c.id=cid and b.user_id=uid and b.revision=rev and b.enabled and b.email=c.email
 and c.birth_date is not null and c.phone is not null
 and pintart_private.phone_login_digest(c.phone||'|'||c.birth_date::text)=fingerprint
 and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<now())
 and not exists(select 1 from pintart_private.admins a where a.user_id=u.id)
 and not exists(select 1 from auth.mfa_factors f where f.user_id=u.id and f.status='verified'))
 or exists(select 1 from pintart_core.clients c join pintart_private.phone_identities i on i.client_id=c.id
 where c.id=cid and i.owner_uid=uid and i.revision=rev and i.enabled
 and pintart_private.phone_login_digest(c.phone||'|'||c.birth_date::text)=fingerprint
 and not exists(select 1 from auth.users u where u.id=uid)))
$function$
;

CREATE OR REPLACE FUNCTION pintart_private.portal_identity()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce(
 (select s.client_id from pintart_private.phone_portal_session s
 where encode(s.token_hash,'hex')=current_setting('pintart.phone_session_hash',true)
 and s.user_id=(select auth.uid()) and s.expires_at>now() and s.last_used>now()-interval '30 minutes'
 and pintart_private.phone_portal_link_ok(s.client_id,s.user_id,s.revision,s.identity_hash)
 limit 1),
 (select c.id from pintart_core.clients c join pintart_private.customer_access b on b.client_id=c.id
 where c.id=pintart_private.portal_candidate_identity()
   and b.user_id=(select auth.uid()) and b.enabled and b.email=c.email
   and not exists(select 1 from pintart_private.phone_identities i where i.client_id=c.id and not i.enabled)))
$function$
;

CREATE OR REPLACE FUNCTION public.pintart_phone_login(phone text, birth text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare normalized text; ph bytea; dob date; chosen record; linked record; ident record; opaque text; fp bytea;
 generic jsonb:=jsonb_build_object('ok',false,'message','Não foi possível entrar. Confira o telefone e a data de nascimento cadastrados ou consulte o estúdio.');
begin
 normalized:=pintart_private.phone_login_normalize(phone);
 ph:=pintart_private.phone_login_digest(coalesce(normalized,'invalid'));
 perform pg_advisory_xact_lock(hashtextextended('pintart_phone_login',0));
 delete from pintart_private.phone_login_attempt where created_at<now()-interval '24 hours';
 delete from pintart_private.phone_portal_session where expires_at<=now() or last_used<now()-interval '30 minutes';
 if (select count(*) from pintart_private.phone_login_attempt where created_at>now()-interval '15 minutes')>=100
 or (select count(*) from pintart_private.phone_login_attempt where phone_hash=ph and created_at>now()-interval '1 hour')>=5
 or (select count(*) from pintart_private.phone_login_attempt where phone_hash=ph)>=12 then
   return generic; end if;
 insert into pintart_private.phone_login_attempt(phone_hash) values(ph);
 if normalized is null or coalesce(birth,'')!~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return generic; end if;
 begin dob:=birth::date; exception when datetime_field_overflow or invalid_datetime_format then return generic; end;
 if dob<date '1900-01-01' or dob>current_date then return generic; end if;
 if (select count(*) from pintart_core.clients c where c.phone=normalized)<>1 then return generic; end if;
 select c.id into chosen from pintart_core.clients c where c.phone=normalized and c.birth_date=dob;
 if not found or not pintart_private.phone_identity_enabled(chosen.id) then return generic; end if;
 fp:=pintart_private.phone_login_digest(normalized||'|'||dob::text);
 select b.user_id,b.revision into linked from pintart_private.customer_access b where b.client_id=chosen.id and b.enabled;
 if exists(select 1 from pintart_private.phone_identities i where i.client_id=chosen.id) or not found
 or not coalesce(pintart_private.phone_portal_link_ok(chosen.id,linked.user_id,linked.revision,fp),false) then
   insert into pintart_private.phone_identities(client_id) values(chosen.id) on conflict(client_id) do nothing;
   select i.owner_uid as user_id,i.revision into ident from pintart_private.phone_identities i where i.client_id=chosen.id and i.enabled;
 else ident:=linked; end if;
 if ident.user_id is null or not pintart_private.phone_portal_link_ok(chosen.id,ident.user_id,ident.revision,fp) then return generic; end if;
 opaque:=encode(extensions.gen_random_bytes(32),'hex');
 delete from pintart_private.phone_portal_session where client_id=chosen.id;
 insert into pintart_private.phone_portal_session(token_hash,client_id,user_id,revision,identity_hash)
 values(sha256(convert_to(opaque,'UTF8')),chosen.id,ident.user_id,ident.revision,fp);
 return jsonb_build_object('ok',true,'token',opaque);
end $function$
;

CREATE OR REPLACE FUNCTION public.pintart_phone_portal(token text, action text, args jsonb DEFAULT '{}'::jsonb)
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
 if action is null or action not in ('catalog','mine','slots','request','cancel','change_slots','change_request','withdraw_change','pix_details','wait_join','wait_accept','wait_withdraw','cashback_request','cashback_withdraw')
 or jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>10000 then
   raise exception 'Operação inválida.' using errcode='22023'; end if;
 update pintart_private.phone_portal_session set last_used=now() where token_hash=s.token_hash;
 perform set_config('pintart.phone_session_hash',encode(s.token_hash,'hex'),true);
 perform set_config('request.jwt.claim.sub',s.user_id::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',s.user_id,'role','authenticated','aal','aal1')::text,true);
 if pintart_private.portal_identity() is distinct from s.client_id then raise exception 'Acesso negado.' using errcode='42501'; end if;
 result:=public.pintart_portal(action,args);
 perform set_config('pintart.phone_session_hash',old_phone_hash,true);
 perform set_config('request.jwt.claim.sub',old_sub,true);
 perform set_config('request.jwt.claims',old_claims,true);
 return result;
end $function$
;

CREATE OR REPLACE FUNCTION pintart_private.portal_dispatch(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid := (select auth.uid()); cid text; p jsonb; v integer; d date; t time; sid text;
  quote jsonb; duration integer; price numeric; req pintart_private.portal_requests%rowtype; result jsonb;
  appt_id text; required_amount numeric := 0; admin_action boolean := action in ('admin_list','admin_decide');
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
      'services',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'category',s.category,'price',s.base_price,'duration',s.duration_minutes) order by s.name)
        from pintart_core.services s where s.active),'[]'::jsonb));
  elsif action='mine' then
    return jsonb_build_object('cashback',(select cashback from pintart_core.clients where id=cid),
      'appointments',coalesce((select jsonb_agg(x order by x->>'date' desc,x->>'time' desc) from
        (select jsonb_build_object('id',a.id,'service',s.name,'date',a.appointment_date,'time',to_char(a.start_time,'HH24:MI'),'price',a.price,'status',a.status) x
         from pintart_core.appointments a join pintart_core.services s on s.id=a.service_id where a.client_id=cid
         order by a.appointment_date desc,a.start_time desc limit 100) q),'[]'::jsonb),
      'requests',coalesce((select jsonb_agg(x order by x->>'created_at' desc) from
        (select jsonb_build_object('id',r.id,'service',r.service_name,'date',r.appointment_date,'time',to_char(r.start_time,'HH24:MI'),'price',r.price,'status',r.status,'created_at',r.created_at) x
         from pintart_private.portal_requests r where r.client_id=cid order by r.created_at desc limit 100) q),'[]'::jsonb));
  elsif action in ('slots','request') then
    sid:=args->>'service_id'; d:=(args->>'date')::date;
    quote:=pintart_private.portal_quote(p,cid,sid,d);
    duration:=(quote->>'duration')::integer; price:=(quote->>'price')::numeric;
    if action='slots' then
      if not pintart_private.priority_allows_new(p,cid,d) then
        return quote||jsonb_build_object('slots','[]'::jsonb,'priority_limited',true,'release_date',d-pintart_private.priority_release_days(p));
      end if;
      select coalesce(jsonb_agg(to_char(x,'HH24:MI') order by x),'[]'::jsonb) into result
      from generate_series(d+coalesce(p#>>'{settings,start}','09:00')::time,
        d+coalesce(p#>>'{settings,end}','18:00')::time-duration*interval '1 minute',interval '30 minutes') x
      where pintart_private.portal_slot_available(p,d,x::time,duration);
      return quote||jsonb_build_object('slots',result);
    end if;
    if coalesce(args->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário inválido.' using errcode='22023'; end if;
    t:=(args->>'time')::time;
    -- Honor an already issued offer if the preference rules were edited later.
    if not pintart_private.priority_allows_new(p,cid,d) and not exists(
      select 1 from pintart_private.portal_waitlist w where w.client_id=cid
        and w.service_id=sid and w.desired_date=d and w.offer_time=t and w.offer_duration=duration
        and w.offer_price=price and w.status='Ofertada' and w.expires_at>now()
        and pintart_private.wait_enabled(p)
    ) then raise exception 'Data em janela de preferência para clientes recorrentes. Consulte a lista de espera.' using errcode='22023'; end if;
    if not coalesce(pintart_private.portal_slot_available(p,d,t,duration),false) then raise exception 'Horário indisponível. Atualize as vagas.' using errcode='22023'; end if;
    if args->>'price' is null or args->>'duration' is null or (args->>'price')::numeric<>price or (args->>'duration')::integer<>duration then
      raise exception 'Preço ou duração atualizado. Consulte os horários novamente.' using errcode='22023';
    end if;
    if (select count(*) from pintart_private.portal_requests r where r.client_id=cid and r.status='Solicitado' and r.appointment_date>= (now() at time zone 'America/Sao_Paulo')::date)>=3 then
      raise exception 'Você já tem três solicitações pendentes. Aguarde o retorno.' using errcode='22023';
    end if;
    if (select count(*) from pintart_private.portal_requests r where r.client_id=cid and r.created_at>now()-interval '24 hours')>=10 then
      raise exception 'Limite de solicitações atingido. Tente amanhã.' using errcode='22023';
    end if;
    insert into pintart_private.portal_requests(owner_uid,client_id,service_id,service_name,appointment_date,start_time,duration_minutes,price)
    values(uid,cid,sid,quote->>'name',d,t,duration,price) returning * into req;
    return jsonb_build_object('id',req.id,'status',req.status);
  elsif action='cancel' then
    update pintart_private.portal_requests r set status='Cancelado',decided_at=now(),decided_by=uid
      where r.id=(args->>'id')::uuid and r.client_id=cid and r.status='Solicitado';
    if not found then raise exception 'Solicitação não encontrada ou já finalizada.' using errcode='22023'; end if;
    return jsonb_build_object('status','Cancelado');
  elsif action='admin_list' then
    return coalesce((select jsonb_agg(x order by x->>'date',x->>'time') from
      (select jsonb_build_object('id',r.id,'client',coalesce(c.name,'Cadastro indisponível'),'service',r.service_name,'date',r.appointment_date,'time',to_char(r.start_time,'HH24:MI'),
        'duration',r.duration_minutes,'price',r.price,'status',r.status,'requires_review',coalesce(c.no_show_count>=coalesce((p#>>'{settings,maxNoShow}')::integer,3),true)) x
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
    quote:=pintart_private.portal_quote(p,req.client_id,req.service_id,req.appointment_date);
    duration:=(quote->>'duration')::integer; price:=(quote->>'price')::numeric;
    if duration<>req.duration_minutes or price<>req.price then raise exception 'Preço ou duração mudou. Recuse e solicite um novo pedido.' using errcode='22023'; end if;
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
      'extras',0,'notes','Solicitação do portal','inspiration','')||case when required_amount>0 then jsonb_build_object('portalSignalRequired',required_amount) else '{}'::jsonb end));
    update public.pintart_state set payload=p,version=v+1 where id=1 and version=v;
    if not found then raise exception 'Painel desatualizado.' using errcode='40001'; end if;
    update pintart_private.portal_requests set status='Aprovado',appointment_id=appt_id,decided_at=now(),decided_by=uid where id=req.id;
    return jsonb_build_object('status','Aprovado','appointment_id',appt_id,'awaiting_signal',required_amount>0);
  end if;
  raise exception 'Operação inválida.' using errcode='22023';
end $function$
;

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
    amount:=case when required>0 then required else round((a.price-pintart_private.cashback_discount(ap))*(p#>>'{settings,signal}')::numeric/100,2) end;
    if amount<=0 or amount>a.price-pintart_private.cashback_discount(ap) then raise exception 'Valor do sinal indisponível. Consulte o estúdio.' using errcode='22023'; end if;
    return jsonb_build_object('amount',amount,'pixKey',p#>>'{settings,pix}','name',p#>>'{settings,pixName}','city',p#>>'{settings,pixCity}','required',required>0);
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
      from generate_series(d+coalesce(p#>>'{settings,start}','09:00')::time,d+coalesce(p#>>'{settings,end}','18:00')::time-a.duration_minutes*interval '1 minute',interval '30 minutes') x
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
end $function$
;

CREATE OR REPLACE FUNCTION pintart_private.portal_loyalty_wait(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=(select auth.uid()); cid text; p jsonb; v integer; base jsonb; rows jsonb; rows2 jsonb;
 w pintart_private.portal_waitlist%rowtype; cr pintart_private.cashback_requests%rowtype;
 a pintart_core.appointments%rowtype; ap jsonb; q jsonb; d date; sid text; period text; amt numeric; cap numeric;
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
     select jsonb_build_object('id',w0.id,'service',coalesce(s.name,'Serviço indisponível'),'date',w0.desired_date,'period',w0.period,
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
       'date',w0.desired_date,'period',w0.period,'status',w0.status,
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
   if (select count(*) from pintart_private.portal_waitlist where status in ('Aguardando','Ofertada'))>=200
     or (select count(*) from pintart_private.portal_waitlist where client_id=cid and status in ('Aguardando','Ofertada'))>=3
     or (select count(*) from pintart_private.portal_waitlist where client_id=cid and created_at>now()-interval '24 hours')>=10
     then raise exception 'Limite de inscrições atingido. Aguarde as ofertas.' using errcode='22023'; end if;
   insert into pintart_private.portal_waitlist(owner_uid,client_id,service_id,desired_date,period) values(uid,cid,sid,d,period) returning * into w;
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
end $function$
;


-- Public registration is insert-only. It cannot claim or modify an existing client.
create function pintart_private.phone_signup(args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare ph text; dob date; nm text; em text; phash bytea; cid text; p jsonb; prior jsonb; h pintart_private.state_head%rowtype;
 generic jsonb:=jsonb_build_object('ok',false,'message','Não foi possível criar o cadastro. Se já possui cadastro, use Entrar; caso contrário, confira os dados ou fale com o estúdio.');
begin
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>3000 then return generic;end if;
 ph:=pintart_private.phone_login_normalize(args->>'phone');
 phash:=pintart_private.phone_login_digest(coalesce(ph,'invalid-signup'));
 -- Bound storage and abuse from unauthenticated signup. Separate from login attempts.
 perform pg_advisory_xact_lock(hashtextextended('pintart_phone_signup',0));
 delete from pintart_private.phone_signup_attempt where created_at<now()-interval '24 hours';
 if (select count(*) from pintart_private.phone_signup_attempt where created_at>now()-interval '1 hour')>=30
 or (select count(*) from pintart_private.phone_signup_attempt where phone_hash=phash and created_at>now()-interval '1 hour')>=3
 or (select count(*) from pintart_private.phone_signup_attempt where phone_hash=phash)>=8 then return generic;end if;
 insert into pintart_private.phone_signup_attempt(phone_hash) values(phash);
 nm:=trim(regexp_replace(coalesce(args->>'name',''),'[[:space:]]+',' ','g'));
 em:=lower(trim(coalesce(args->>'email','')));
 if ph is null or char_length(nm) not between 3 and 120 or nm!~ '[[:alpha:]]' or coalesce(args->>'birth','')!~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
 or (em<>'' and (char_length(em)>254 or em !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' or em like '%.invalid'))
 or args->'accept' is distinct from 'true'::jsonb then return generic;end if;
 begin dob:=(args->>'birth')::date;exception when datetime_field_overflow or invalid_datetime_format then return generic;end;
 if dob<date '1900-01-01' or dob>(now() at time zone 'America/Sao_Paulo')::date then return generic;end if;
 select * into strict h from pintart_private.state_head where id=1 for update;
 if exists(select 1 from pintart_core.clients c where pintart_private.phone_login_normalize(c.phone)=ph or (em<>'' and c.email=em)) then return generic;end if;
 prior:=pintart_core.reconstruct_state();
 if not pintart_core.snapshot_integrity() or (select source_version from pintart_core.sync_cursor where id=1) is distinct from h.version then raise exception 'Dados indisponíveis. Consulte o estúdio.' using errcode='23514';end if;
 cid:=gen_random_uuid()::text;
 if em='' then em:='portal-'||cid||'@pintart.invalid';end if;
 p:=jsonb_set(prior,'{clients}',(prior->'clients')||jsonb_build_array(jsonb_build_object(
 'id',cid,'name',nm,'phone',ph,'birth',dob::text,'email',em,'last','','cashback',0,'noshow',0,'notes','','consent',false,
 'emailNotifications',false,'maintenanceEmailConsent',false,'signupSource','portal','registeredAt',now())));
 perform pintart_private.validate_payload(p,prior);
 perform pintart_private.validate_finance_transition(p,prior);
 perform pintart_private.validate_fiscal(p);
 perform pintart_private.validate_directory(p,prior);
 perform pintart_private.validate_stock_packages(p,prior);
 perform pintart_private.validate_signal_transition(p,prior);
 perform pintart_private.validate_cashback_transition(p,prior);
 insert into pintart_private.state_backup(id,version,payload,original_updated_at,original_updated_by,captured_at)
 values(1,h.version,prior,h.updated_at,h.updated_by,now()) on conflict(id) do update set version=excluded.version,payload=excluded.payload,original_updated_at=excluded.original_updated_at,original_updated_by=excluded.original_updated_by,captured_at=excluded.captured_at;
 perform pintart_core.sync_state(p,h.version+1);
 perform pintart_core.sync_pix_document(p);
 perform pintart_core.sync_document_metadata(p);
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from p then raise exception 'Falha de integridade.' using errcode='23514';end if;
 update pintart_private.state_head set version=h.version+1,updated_at=now(),updated_by=null where id=1;
 insert into pintart_private.audit(version,actor) values(h.version+1,null);
 insert into pintart_private.phone_identities(client_id) values(cid);
 return jsonb_build_object('ok',true);
exception when unique_violation then return generic;
end $$;
revoke all on function pintart_private.phone_signup(jsonb) from public,anon,authenticated;
grant execute on function pintart_private.phone_signup(jsonb) to anon,authenticated;
create function public.pintart_phone_signup(args jsonb) returns jsonb
language sql security invoker set search_path='' as $$select pintart_private.phone_signup(args)$$;
revoke all on function public.pintart_phone_signup(jsonb) from public,anon,authenticated;
grant execute on function public.pintart_phone_signup(jsonb) to anon,authenticated;

-- Administrator may disable all phone sessions for a client. Legacy revocations stay effective.
create function pintart_private.phone_admin(action text,cid text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare ident pintart_private.phone_identities%rowtype; c pintart_core.clients%rowtype;
begin
 if (select auth.uid()) is null or not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
 select * into c from pintart_core.clients where id=cid;
 if not found then raise exception 'Cliente não encontrada.' using errcode='22023';end if;
 if action='disable' then
  insert into pintart_private.phone_identities(client_id,enabled) values(cid,false) on conflict(client_id) do update set enabled=false,revision=pintart_private.phone_identities.revision+1;
  delete from pintart_private.phone_portal_session where client_id=cid;
 elsif action='enable' then
  if c.phone is null or c.birth_date is null then raise exception 'Cadastre telefone e data de nascimento.' using errcode='22023';end if;
  if exists(select 1 from pintart_private.customer_access where client_id=cid and not enabled) then raise exception 'Há uma revogação de acesso anterior. Revise o vínculo em Preparar operação.' using errcode='22023';end if;
  insert into pintart_private.phone_identities(client_id,enabled) values(cid,true) on conflict(client_id) do update set enabled=true,revision=pintart_private.phone_identities.revision+1;
  delete from pintart_private.phone_portal_session where client_id=cid;
 elsif action is distinct from 'status' then raise exception 'Operação inválida.' using errcode='22023';end if;
 return jsonb_build_object('enabled',pintart_private.phone_identity_enabled(cid),'has_phone',c.phone is not null,'has_birth',c.birth_date is not null);
end $$;
revoke all on function pintart_private.phone_admin(text,text) from public,anon,authenticated;
grant execute on function pintart_private.phone_admin(text,text) to authenticated;
create function public.pintart_phone_admin(action text,cid text) returns jsonb
language sql security invoker set search_path='' as $$select pintart_private.phone_admin(action,cid)$$;
revoke all on function public.pintart_phone_admin(text,text) from public,anon,authenticated;
grant execute on function public.pintart_phone_admin(text,text) to authenticated;

-- Keep canonical telephone format at the write boundary; existing records already normalized.
create function pintart_private.validate_phone_format(p jsonb,prior jsonb) returns void
language plpgsql stable set search_path='' as $$
declare r jsonb; old_r jsonb; collection text;
begin
 foreach collection in array array['clients','suppliers'] loop
  for r in select value from jsonb_array_elements(coalesce(p->collection,'[]'::jsonb)) loop
   select value into old_r from jsonb_array_elements(coalesce(prior->collection,'[]'::jsonb)) where value->>'id'=r->>'id';
   if r->>'phone' is distinct from old_r->>'phone' and coalesce(r->>'phone','')<>'' and (pintart_private.phone_login_normalize(r->>'phone') is distinct from r->>'phone') then raise exception 'Use telefone com +55, DDD e número.' using errcode='23514';end if;
  end loop;
 end loop;
 if p#>>'{settings,phone}' is distinct from prior#>>'{settings,phone}' and coalesce(p#>>'{settings,phone}','')<>'' and pintart_private.phone_login_normalize(p#>>'{settings,phone}') is distinct from p#>>'{settings,phone}' then raise exception 'Use WhatsApp do estúdio com +55 e DDD.' using errcode='23514';end if;
end $$;
revoke all on function pintart_private.validate_phone_format(jsonb,jsonb) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION pintart_private.write_relational_state()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare hv integer; prior jsonb;
begin
 if (select auth.uid()) is null or not (select pintart_private.is_admin()) then raise exception 'Acesso negado' using errcode='42501';end if;
 select version into strict hv from pintart_private.state_head where id=1 for update;
 prior:=pintart_core.reconstruct_state();
 if new.id is distinct from old.id or new.version is distinct from old.version+1 or hv<>old.version or prior is distinct from old.payload
 then raise exception 'Versão inválida. Recarregue os dados.' using errcode='40001';end if;
 if jsonb_typeof(new.payload) is distinct from 'object' or octet_length(new.payload::text)>4000000
 then raise exception 'Documento inválido.' using errcode='23514';end if;
 if not pintart_core.snapshot_integrity() or (select source_version from pintart_core.sync_cursor where id=1) is distinct from hv
 then raise exception 'Dados relacionais inconsistentes.' using errcode='23514';end if;
 perform pintart_private.validate_payload(new.payload,prior);
 perform pintart_private.validate_phone_format(new.payload,prior);
 perform pintart_private.validate_finance_transition(new.payload,prior);
 perform pintart_private.validate_fiscal(new.payload);
 perform pintart_private.validate_directory(new.payload,prior);
 perform pintart_private.validate_stock_packages(new.payload,prior);
 perform pintart_private.validate_signal_transition(new.payload,prior);
 perform pintart_private.validate_cashback_transition(new.payload,prior);
 insert into pintart_private.state_backup(id,version,payload,original_updated_at,original_updated_by,captured_at)
   values(old.id,old.version,prior,old.updated_at,old.updated_by,now())
   on conflict (id) do update set version=excluded.version,payload=excluded.payload,
     original_updated_at=excluded.original_updated_at,original_updated_by=excluded.original_updated_by,captured_at=excluded.captured_at;
 perform pintart_core.sync_state(new.payload,new.version);
 perform pintart_core.sync_pix_document(new.payload);
 perform pintart_core.sync_document_metadata(new.payload);
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from new.payload
 then raise exception 'Falha de integridade relacional.' using errcode='23514';end if;
 new.updated_at:=now();new.updated_by:=(select auth.uid());
 update pintart_private.state_head set version=new.version,updated_at=new.updated_at,updated_by=new.updated_by where id=1;
 insert into pintart_private.audit(version,actor) values(new.version,new.updated_by);
 return new;
end $function$
;
