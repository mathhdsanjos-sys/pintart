-- Portal passwordless: pre-existing customer link and confirmed identity remain required.
-- Never mint a general Supabase Auth JWT from static identifiers. Only a short-lived
-- capability for the fixed customer RPC operations is returned.
create table pintart_private.phone_login_secret(
 id boolean primary key default true check(id),
 pepper bytea not null
);
insert into pintart_private.phone_login_secret(pepper) values(extensions.gen_random_bytes(32));
create table pintart_private.phone_login_attempt(
 id bigint generated always as identity primary key,
 phone_hash bytea not null,
 created_at timestamptz not null default now()
);
create index phone_login_attempt_recent on pintart_private.phone_login_attempt(created_at);
create index phone_login_attempt_phone on pintart_private.phone_login_attempt(phone_hash,created_at);
create table pintart_private.phone_portal_session(
 token_hash bytea primary key,
 client_id text not null references pintart_core.clients(id) on delete cascade,
 user_id uuid not null,
 revision integer not null,
 identity_hash bytea not null,
 created_at timestamptz not null default now(),
 last_used timestamptz not null default now(),
 expires_at timestamptz not null default now()+interval '8 hours'
);
create index phone_portal_session_expiry on pintart_private.phone_portal_session(expires_at);
alter table pintart_private.phone_login_secret enable row level security;
alter table pintart_private.phone_login_attempt enable row level security;
alter table pintart_private.phone_portal_session enable row level security;
revoke all on pintart_private.phone_login_secret,pintart_private.phone_login_attempt,pintart_private.phone_portal_session from public,anon,authenticated;
revoke all on sequence pintart_private.phone_login_attempt_id_seq from public,anon,authenticated;

create function pintart_private.phone_login_digest(v text) returns bytea
language sql stable security invoker set search_path='' as $$
 select extensions.hmac(convert_to(v,'UTF8'),pepper,'sha256') from pintart_private.phone_login_secret where id
$$;
create function pintart_private.phone_login_normalize(v text) returns text
language plpgsql immutable set search_path='' as $$
declare digits text;
begin
 if length(coalesce(v,''))>30 or coalesce(v,'')!~ '^[+0-9 ()-]+$' then return null; end if;
 digits:=regexp_replace(v,'[^0-9]','','g');
 if length(digits) between 10 and 11 then digits:='55'||digits; end if;
 if digits!~ '^55[1-9][0-9][0-9]{8,9}$' then return null; end if;
 return '+'||digits;
end $$;
-- Explicit enrollment, no administrative identity, and no downgrade of existing MFA.
create function pintart_private.phone_portal_link_ok(cid text, uid uuid, rev integer, fingerprint bytea) returns boolean
language sql stable security invoker set search_path='' as $$
 select exists(select 1 from pintart_core.clients c join pintart_private.customer_access b on b.client_id=c.id
 join auth.users u on u.id=b.user_id and lower(trim(u.email))=c.email
 where c.id=cid and b.user_id=uid and b.revision=rev and b.enabled and b.email=c.email
 and c.birth_date is not null and c.phone is not null
 and pintart_private.phone_login_digest(c.phone||'|'||c.birth_date::text)=fingerprint
 and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<now())
 and not exists(select 1 from pintart_private.admins a where a.user_id=u.id)
 and not exists(select 1 from auth.mfa_factors f where f.user_id=u.id and f.status='verified'))
$$;
-- Login attempts persist even on invalid credentials. Global + per-number throttles
-- deliberately fail closed, including unknown phone numbers; no account enumeration.
create function public.pintart_phone_login(phone text, birth text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare normalized text; ph bytea; dob date; chosen record; opaque text; fp bytea;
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
 select c.id,b.user_id,b.revision into chosen from pintart_core.clients c
 join pintart_private.customer_access b on b.client_id=c.id
 where c.phone=normalized and c.birth_date=dob and b.enabled;
 if not found then return generic; end if;
 fp:=pintart_private.phone_login_digest(normalized||'|'||dob::text);
 if not pintart_private.phone_portal_link_ok(chosen.id,chosen.user_id,chosen.revision,fp) then return generic; end if;
 opaque:=encode(extensions.gen_random_bytes(32),'hex');
 delete from pintart_private.phone_portal_session where client_id=chosen.id;
 insert into pintart_private.phone_portal_session(token_hash,client_id,user_id,revision,identity_hash)
 values(sha256(convert_to(opaque,'UTF8')),chosen.id,chosen.user_id,chosen.revision,fp);
 return jsonb_build_object('ok',true,'token',opaque);
end $$;

-- A narrow capability endpoint. No general-purpose SQL, auth, or admin actions.
-- The original portal ownership checks run for the bound customer's UUID, not
-- a caller-supplied customer ID. The temporary request context is restored.
create function public.pintart_phone_portal(token text, action text, args jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare s pintart_private.phone_portal_session%rowtype;
 old_sub text:=coalesce(current_setting('request.jwt.claim.sub',true),'');
 old_claims text:=coalesce(current_setting('request.jwt.claims',true),'');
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
 perform set_config('request.jwt.claim.sub',s.user_id::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',s.user_id,'role','authenticated','aal','aal1')::text,true);
 if pintart_private.portal_identity() is distinct from s.client_id then raise exception 'Acesso negado.' using errcode='42501'; end if;
 result:=public.pintart_portal(action,args);
 perform set_config('request.jwt.claim.sub',old_sub,true);
 perform set_config('request.jwt.claims',old_claims,true);
 return result;
end $$;
revoke all on function pintart_private.phone_login_digest(text),pintart_private.phone_login_normalize(text),pintart_private.phone_portal_link_ok(text,uuid,integer,bytea) from public,anon,authenticated;
revoke all on function public.pintart_phone_login(text,text),public.pintart_phone_portal(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.pintart_phone_login(text,text),public.pintart_phone_portal(text,text,jsonb) to anon;

-- Rollback-only integration tests. Never create a real customer or session.
do $test$
declare uid uuid:=gen_random_uuid(); cid text:='phone_portal_test'; result jsonb; tok text; orig text:=coalesce(current_setting('request.jwt.claim.sub',true),'');
begin
 begin
  insert into auth.users(id,email,email_confirmed_at,role,aud) values(uid,'phone-portal-test@example.invalid',now(),'authenticated','authenticated');
  insert into pintart_core.clients(id,name,email,phone,birth_date,cashback,no_show_count,consent)
  values(cid,'Cliente teste','phone-portal-test@example.invalid','+5547999990000','1997-02-03',0,0,false);
  insert into pintart_private.customer_access(client_id,user_id,email,enabled,revision,changed_by) values(cid,uid,'phone-portal-test@example.invalid',true,1,uid);
  result:=public.pintart_phone_login('47999990000','1997-02-04');
  if result->>'ok'<>'false' then raise exception 'Wrong date authenticated';end if;
  result:=public.pintart_phone_login('(47) 99999-0000','1997-02-03');
  if result->>'ok'<>'true' then raise exception 'Correct credentials rejected';end if;
  tok:=result->>'token';
  result:=public.pintart_phone_portal(tok,'catalog','{}');
  if result->>'name' is distinct from 'Cliente teste' then raise exception 'Catalog not bound to customer';end if;
  if current_setting('request.jwt.claim.sub',true) is distinct from orig then raise exception 'Claims leaked';end if;
  if (public.pintart_phone_portal(repeat('0',64),'catalog','{}')->>'session_expired') is distinct from 'true' then raise exception 'Forged token accepted';end if;
  begin
    perform public.pintart_phone_portal(tok,'admin_list','{}');
    raise exception 'Admin action allowed';
  exception when invalid_parameter_value then null;end;
  update pintart_private.customer_access set enabled=false,revision=2 where client_id=cid;
  if (public.pintart_phone_portal(tok,'catalog','{}')->>'session_expired') is distinct from 'true' then raise exception 'Revoked token accepted';end if;
  raise exception using errcode='P7777',message='rollback phone login fixtures';
 exception when sqlstate 'P7777' then null;end;
end $test$;
