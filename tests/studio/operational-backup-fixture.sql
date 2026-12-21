-- Synthetic identities and rows roll back; no invitation is sent.
do $test$
declare p jsonb; v integer; basev integer; admin_id uuid; sid uuid; u1 uuid:=gen_random_uuid(); u2 uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid(); admin_claims text; q jsonb;
begin
 select payload,version into strict p,basev from public.pintart_state where id=1;
 select user_id into strict admin_id from pintart_private.admins limit 1;
 select id into strict sid from auth.sessions where user_id=admin_id order by created_at desc limit 1;
 admin_claims:=jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2','session_id',sid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text;
 begin
  insert into auth.users(id,email,email_confirmed_at,role,aud) values
   (u1,'stage17-one@example.invalid',now(),'authenticated','authenticated'),
   (u2,'stage17-two@example.invalid',null,'authenticated','authenticated'),
   (outsider,'stage17-out@example.invalid',now(),'authenticated','authenticated');
  p:=jsonb_set(p,'{clients}',(p->'clients')||jsonb_build_array(
   jsonb_build_object('id','stage17_c1','name','Fixture One','email','stage17-one@example.invalid','cashback',0,'noshow',0,'consent',false),
   jsonb_build_object('id','stage17_c2','name','Fixture Two','email','stage17-two@example.invalid','cashback',0,'noshow',0,'consent',false)));
  perform set_config('request.jwt.claims',admin_claims,true);
  perform public.pintart_admin_state('save',jsonb_build_object('version',basev,'patch',p,'remove','[]'::jsonb));v:=basev+1;
  set constraints all immediate;
  execute 'set local role authenticated';
  q:=public.pintart_operational_backup();
  if q->>'scope'<>'operational' or q->>'version'<>v::text or not exists(select 1 from jsonb_array_elements(q#>'{payload,clients}') x where x->>'id'='stage17_c1') or (select count(*) from jsonb_object_keys(q->'records'))<>(case q->>'schemaVersion' when '1' then 9 when '2' then 10 when '3' then 12 when '4' then 16 when '5' then 18 when '6' then 26 when '7' then 29 when '8' then 30 when '9' then 32 when '10' then 37 else -1 end) or q#>'{records,audit}' is null or q ? 'auth' or q->'records' ? 'admins' then raise exception 'export inventory invalid';end if;
  q:=public.pintart_launch('status','{}');
  if q->>'integrity'<>'true' or q->>'version'<>v::text or not exists(select 1 from jsonb_array_elements(q->'clients') x where x->>'id'='stage17_c1' and x->>'status'='Conta confirmada' and x->>'can_bind'='true') then raise exception 'status check failed';end if;
  if q::text like '%'||u1::text||'%' or q::text like '%'||u2::text||'%' then raise exception 'Auth UUID exposed';end if;
  if public.pintart_customer_activation() then raise exception 'admin activation accepted';end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal1')::text,true);
  begin perform public.pintart_operational_backup();raise exception 'AAL1 backup accepted';exception when insufficient_privilege then null;end;
  begin perform public.pintart_launch('status','{}');raise exception 'AAL1 accepted';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u1,'role','authenticated','aal','aal1')::text,true);
  if not public.pintart_customer_activation() then raise exception 'invitation activation refused';end if;
  begin perform public.pintart_portal('catalog','{}');raise exception 'unlinked user read catalog';exception when insufficient_privilege then null;end;
  begin perform public.pintart_operational_backup();raise exception 'customer read backup';exception when insufficient_privilege then null;end;
  begin perform public.pintart_launch('status','{}');raise exception 'customer read admin list';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider,'role','authenticated','aal','aal1')::text,true);
  if public.pintart_customer_activation() then raise exception 'outsider activation accepted';end if;
  perform set_config('request.jwt.claims',admin_claims,true);
  q:=public.pintart_launch('bind',jsonb_build_object('version',v,'client_id','stage17_c1','revision',0,'reason','Fixture confirmed'));
  if not exists(select 1 from jsonb_array_elements(q->'clients') x where x->>'id'='stage17_c1' and x->>'status'='Acesso liberado' and x->>'revision'='1') then raise exception 'bind failed';end if;
  q:=public.pintart_launch('bind',jsonb_build_object('version',v,'client_id','stage17_c2','revision',0,'reason','Fixture pending'));
  if not exists(select 1 from jsonb_array_elements(q->'clients') x where x->>'id'='stage17_c2' and x->>'status'='Vínculo aguardando confirmação') then raise exception 'pending bind failed';end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u1,'role','authenticated','aal','aal1')::text,true);
  q:=public.pintart_portal('catalog','{}');
  if q->>'name'<>'Fixture One' then raise exception 'wrong linked customer';end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u2,'role','authenticated','aal','aal1')::text,true);
  begin perform public.pintart_portal('catalog','{}');raise exception 'unconfirmed linked account allowed';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims',admin_claims,true);
  begin perform public.pintart_launch('revoke',jsonb_build_object('version',v,'client_id','stage17_c1','revision',0,'reason','Fixture stale'));raise exception 'stale revision accepted';exception when serialization_failure then null;end;
  q:=public.pintart_launch('revoke',jsonb_build_object('version',v,'client_id','stage17_c1','revision',1,'reason','Fixture revocation'));
  if not exists(select 1 from jsonb_array_elements(q->'clients') x where x->>'id'='stage17_c1' and x->>'status'='Acesso revogado' and x->>'revision'='2') then raise exception 'revoke failed';end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u1,'role','authenticated','aal','aal1')::text,true);
  begin perform public.pintart_portal('catalog','{}');raise exception 'revoked session read catalog';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims',admin_claims,true);
  q:=public.pintart_operational_backup();
  if not exists(select 1 from jsonb_array_elements(q#>'{records,customer_access}') x where x->>'client_id'='stage17_c1' and x->>'enabled'='false')
     or (select count(*) from jsonb_array_elements(q#>'{records,customer_access_events}') x where x->>'client_id'='stage17_c1')<>2
     or (q#>>'{counts,customer_access_events}')::integer<>jsonb_array_length(q#>'{records,customer_access_events}')
     or q->>'version'<>v::text then raise exception 'backup linkage/audit mismatch';end if;
  execute 'reset role';
  if (select count(*) from pintart_private.customer_access_events where client_id='stage17_c1')<>2 or (select version from pintart_private.state_head)<>v then raise exception 'audit or version mismatch';end if;
  raise exception 'rollback_stage18_fixture' using errcode='P0002';
 exception when no_data_found then if sqlerrm<>'rollback_stage18_fixture' then raise;end if;
 end;
 if (select version from pintart_private.state_head)<>basev or exists(select 1 from auth.users where id in(u1,u2,outsider)) or exists(select 1 from pintart_private.customer_access_events where client_id in ('stage17_c1','stage17_c2')) then raise exception 'fixture rollback failed';end if;
end $test$;
select 'stage18_fixture_passed' as result;
