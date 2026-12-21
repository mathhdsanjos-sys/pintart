-- Synthetic profile; all writes roll back and no messages are sent.
do $test$
declare v integer; n integer; p text; nm text:='Cliente Fixture '||gen_random_uuid()::text; args jsonb; q jsonb; cid text; tok text;
begin
 select version into strict v from pintart_private.state_head where id=1;
 select count(*) into n from pintart_core.appointments;
 select '+5547'||lpad(x::text,9,'0') into p from generate_series(900000000,900000100) x where not exists(select 1 from pintart_core.clients c where c.phone='+5547'||lpad(x::text,9,'0')) limit 1;
 if p is null then raise exception 'Missing fixture number';end if;
 begin
  perform set_config('request.jwt.claims','{"role":"anon"}',true);
  execute 'set local role anon';
  args:=jsonb_build_object('name',nm,'phone',p,'birth','1990-01-02','accept',true);
  q:=public.pintart_phone_signup(args);
  if q->>'ok'<>'true' then raise exception 'Signup failed';end if;
  execute 'reset role';
  select id into strict cid from pintart_core.clients where phone=p;
  if (select count(*) from pintart_core.appointments)<>n or not exists(select 1 from pintart_private.phone_identities where client_id=cid) then raise exception 'Invalid independent signup';end if;
  execute 'set local role anon';
  q:=public.pintart_phone_signup(args||jsonb_build_object('phone','(47) '||substring(p from 6)));
  if q->>'ok'<>'false' then raise exception 'Duplicate phone accepted';end if;
  execute 'set local role anon';
  q:=public.pintart_phone_signup(args||jsonb_build_object('phone','+5548900000000'));
  if q->>'ok'<>'false' then raise exception 'Duplicate name and birth accepted';end if;
  q:=public.pintart_phone_login(p,'1990-01-03');
  if q->>'ok'<>'false' then raise exception 'Incorrect birth accepted';end if;
  q:=public.pintart_phone_login(p,'1990-01-02');tok:=q->>'token';
  if q->>'ok'<>'true' or coalesce(tok,'')='' then raise exception 'Login failed';end if;
  q:=public.pintart_phone_portal(tok,'catalog','{}');
  if q->>'name' is distinct from nm or q ? 'recurrences' or q ? 'notes' then raise exception 'Invalid customer scope';end if;
  q:=public.pintart_phone_portal(tok,'mine','{}');
  if q->'appointments'<>'[]'::jsonb or q->'requests'<>'[]'::jsonb then raise exception 'Customer isolation failed';end if;
  begin perform public.pintart_phone_portal(tok,'admin_list','{}');raise exception 'Admin action allowed';exception when invalid_parameter_value then null;end;
  if has_function_privilege('anon','public.pintart_recurring_approve(text,integer)','execute') then raise exception 'Anonymous recurrence approval allowed';end if;
  perform public.pintart_phone_portal(tok,'logout','{}');
  q:=public.pintart_phone_portal(tok,'mine','{}');
  if q->>'session_expired'<>'true' then raise exception 'Logout failed';end if;
  execute 'reset role';
  if not pintart_core.snapshot_integrity() then raise exception 'Snapshot invalid';end if;
  raise exception 'rollback fixture' using errcode='P0004';
 exception when sqlstate 'P0004' then null;end;
 if (select version from pintart_private.state_head where id=1)<>v or exists(select 1 from pintart_core.clients where phone=p) then raise exception 'Fixture not rolled back';end if;
end $test$;
select 'phone_signup_actual_anon_pass' as result;
