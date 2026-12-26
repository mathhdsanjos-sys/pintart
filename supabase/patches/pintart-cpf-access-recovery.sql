-- Migration is additive; legacy attempt records are retained with an unknown outcome.
begin;
alter table pintart_private.phone_login_attempt add column if not exists successful boolean, add column if not exists origin_hash bytea, add column if not exists failure_kind text;
create index if not exists phone_login_attempt_origin_failure on pintart_private.phone_login_attempt(origin_hash,created_at) where successful=false;
CREATE OR REPLACE FUNCTION pintart_private.pintart_phone_login(phone text, birth text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare normalized text; ph bytea; dob date; chosen record; linked record; ident record; opaque text; fp bytea; attempt_id bigint;
 generic jsonb:=jsonb_build_object('ok',false,'message','Não foi possível entrar. Confira o telefone e a data de nascimento cadastrados ou consulte o estúdio.');
begin
 normalized:=pintart_private.phone_login_normalize(phone);
 ph:=pintart_private.phone_login_digest(coalesce(normalized,'invalid'));
 perform pg_advisory_xact_lock(hashtextextended('pintart_phone_login',0));
 delete from pintart_private.phone_login_attempt where created_at<now()-interval '24 hours';
 delete from pintart_private.phone_portal_session where expires_at<=now() or last_used<now()-interval '30 minutes';
 if (select count(*) from pintart_private.phone_login_attempt where created_at>now()-interval '15 minutes')>=100
 or (select count(*) from pintart_private.phone_login_attempt where phone_hash=ph and successful=false and created_at>now()-interval '1 hour')>=5
 or (select count(*) from pintart_private.phone_login_attempt where phone_hash=ph and successful=true)>=30 then
   return jsonb_build_object('ok',false,'status','rate_limited'); end if;
 insert into pintart_private.phone_login_attempt(phone_hash,successful) values(ph,false) returning id into attempt_id;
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
 update pintart_private.phone_login_attempt set successful=true where id=attempt_id;
 return jsonb_build_object('ok',true,'token',opaque);
end $function$;
CREATE OR REPLACE FUNCTION public.pintart_first_access(a jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
declare
 doc text:=a->>'cpf'; dob text:=a->>'birth'; signup boolean:=a?'name'; em text; cid text; ph text; registered_birth date;
 k1 bytea; k2 bytea; ip_key bytea; pin text:=coalesce(a->>'pin',''); rec record; res jsonb;
 attempt_id bigint; failures integer; last_success bigint; recovery boolean:=false; verified boolean:=false; matches boolean:=false;
 fail jsonb:='{"ok":false,"status":"invalid_data"}'; limited jsonb:='{"ok":false,"status":"rate_limited"}';
begin
 if coalesce(a->>'origin_ip','')!~'^[a-fA-F0-9:.]{3,48}$' or not coalesce(pintart_private.valid_profile_cpf(doc),false) or coalesce(dob,'')!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or length(a::text)>12000 then return fail; end if;
 begin perform dob::date; exception when datetime_field_overflow or invalid_datetime_format then return fail;end;
 perform pg_advisory_xact_lock(hashtextextended('first_access',0));
 k1:=pintart_private.phone_login_digest('cpf:'||doc);
 ip_key:=pintart_private.phone_login_digest('login-ip:'||(a->>'origin_ip'));
 delete from pintart_private.phone_login_attempt where created_at<now()-interval '24 hours';
 -- A successful login consumes only the daily successful-access quota. All requests still count toward the global guard.
 if (select count(*) from pintart_private.phone_login_attempt where created_at>now()-interval '15 minutes')>=100
 or (select count(*) from pintart_private.phone_login_attempt where phone_hash=k1 and successful=true)>=30
 or (select count(*) from pintart_private.phone_login_attempt where phone_hash=k1 and successful=false and created_at>now()-interval '1 hour')>=10
 or (select count(*) from pintart_private.phone_login_attempt where origin_hash=ip_key and successful=false and created_at>now()-interval '1 hour')>=20 then return limited;end if;
 insert into pintart_private.phone_login_attempt(phone_hash,origin_hash,successful) values(k1,ip_key,false) returning id into attempt_id;
 if signup then
  if exists(select from pintart_private.customer_details where cpf=doc) then return jsonb_build_object('ok',false,'status','already_registered');end if;
  em:=lower(trim(a->>'email'));ph:=pintart_private.phone_login_normalize(a->>'phone');
  if ph is null or a->'accept' is distinct from 'true'::jsonb or exists(select from pintart_core.clients where phone=ph or lower(email)=em) then return fail;end if;
 else
  if not exists(select 1 from pintart_private.customer_details where cpf=doc) then return jsonb_build_object('ok',false,'status','not_registered');end if;
  if (select count(*) from pintart_private.customer_details where cpf=doc)<>1 then return fail;end if;
  select c.id,c.phone,lower(trim(c.email)),c.birth_date into cid,ph,em,registered_birth from pintart_core.clients c join pintart_private.customer_details d on d.client_id=c.id where d.cpf=doc for update of c,d;
  if cid is null or ph is null or not pintart_private.phone_identity_enabled(cid) then return fail;end if;
  matches:=registered_birth is not null and registered_birth::text=dob;
  verified:=exists(select 1 from pintart_private.first_access where client_id=cid);
  select max(id) into last_success from pintart_private.phone_login_attempt where phone_hash=k1 and successful=true;
  if not matches then update pintart_private.phone_login_attempt set failure_kind='credentials' where id=attempt_id;end if;
  select count(*) into failures from pintart_private.phone_login_attempt where phone_hash=k1 and failure_kind='credentials' and successful=false and (last_success is null or id>last_success);
  recovery:=failures>=3;
  if not matches and not recovery then return jsonb_build_object('ok',false,'status','invalid_credentials');end if;
  if matches and verified and not recovery then
   res:=pintart_private.pintart_phone_login(ph,dob);
   if res->>'ok'='true' then update pintart_private.phone_login_attempt set successful=true where id=attempt_id;return res;end if;
   if res->>'status'='rate_limited' then return limited;end if;
   return fail;
  end if;
 end if;
 if coalesce(em,'')!~'^[a-z0-9_.+%-]+@[a-z0-9.-]+[.][a-z]{2,}$' or length(em)>254 or em like '%.invalid' then return jsonb_build_object('ok',false,'status','contact_studio');end if;
 -- Recovery binds to the registered identity, not to the mistyped birth date.
 k2:=pintart_private.phone_login_digest(case when recovery then 'recovery|'||cid||'|'||em else (a-'pin'-'origin_ip')::text||'|'||em||'|'||coalesce(cid,'new') end);
 delete from pintart_private.first_codes where sent<now()-interval '10 minutes';
 select * into rec from pintart_private.first_codes where k=k1;
 if pin='' then
  if rec.sent>now()-interval '60 seconds' and rec.binding=k2 then return jsonb_build_object('waiting',true,'status',case when recovery then 'recovery_required' else 'first_access_required' end);end if;
  delete from pintart_private.first_limits where ts<now()-interval '24 hours';
  if (select count(*) from pintart_private.first_limits)>=40 or
    (select count(*) from pintart_private.first_limits where ip=pintart_private.phone_login_digest(a->>'origin_ip') and ts>now()-interval '1 hour')>=5 or
    (select count(*) from pintart_private.first_limits where recipient=pintart_private.phone_login_digest(split_part(split_part(em,'@',1),'+',1)||'@'||split_part(em,'@',2)))>=3 then return limited;end if;
  insert into pintart_private.first_limits(ip,recipient) values(pintart_private.phone_login_digest(a->>'origin_ip'),pintart_private.phone_login_digest(split_part(split_part(em,'@',1),'+',1)||'@'||split_part(em,'@',2)));
  pin:=lpad((('x'||encode(extensions.gen_random_bytes(4),'hex'))::bit(32)::bigint%1000000)::text,6,'0');
  insert into pintart_private.first_codes(k,binding,digest,sent,tries) values(k1,k2,pintart_private.phone_login_digest(doc||pin),now(),0) on conflict(k) do update set binding=k2,digest=excluded.digest,sent=now(),tries=0;
  return jsonb_build_object('recipient',em,'pin',pin,'status',case when recovery then 'recovery_required' else 'first_access_required' end);
 end if;
 if rec.k is null or rec.tries>=5 then return jsonb_build_object('ok',false,'status',case when recovery then 'recovery_invalid_code' else 'invalid_code' end);end if;
 update pintart_private.first_codes set tries=tries+1 where k=k1;
 if rec.binding<>k2 or rec.digest<>pintart_private.phone_login_digest(doc||pin) then return jsonb_build_object('ok',false,'status',case when recovery then 'recovery_invalid_code' else 'invalid_code' end);end if;
 if recovery and not matches then return jsonb_build_object('ok',false,'status','recovery_invalid_data');end if;
 if signup then
  res:=pintart_private.phone_signup(a-'pin'-'cpf'-'origin_ip');
  if res->>'ok' is distinct from 'true' then return fail;end if;
  select id into strict cid from pintart_core.clients where phone=ph and email=em;
  insert into pintart_private.customer_details(client_id,cpf) values(cid,doc) on conflict(client_id) do update set cpf=excluded.cpf;
 end if;
 insert into pintart_private.first_access(client_id) values(cid) on conflict(client_id) do nothing;
 delete from pintart_private.first_codes where k=k1;
 res:=pintart_private.pintart_phone_login(ph,dob);
 if res->>'ok'='true' then update pintart_private.phone_login_attempt set successful=true where id=attempt_id;return res;end if;
 if res->>'status'='rate_limited' then return limited;end if;
 return fail;
end $function$;
revoke all on function public.pintart_first_access(jsonb) from public,anon,authenticated;
grant execute on function public.pintart_first_access(jsonb) to service_role;
revoke all on function pintart_private.pintart_phone_login(text,text) from public,anon,authenticated,service_role;
commit;
