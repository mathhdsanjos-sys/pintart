-- Empty isolated homologation only. No actual provider, cron, or business rows.
begin;
do $test$
declare actor uuid; sess uuid; claims text; z jsonb; rid uuid; challenge text:=repeat('b',64); payload jsonb; preview text; archive jsonb; restored jsonb;
begin
 if exists(select 1 from pintart_core.clients) or exists(select 1 from pintart_core.appointments)
 or exists(select 1 from pintart_private.academy_enrollments) or exists(select 1 from pintart_private.email_test_outbox)
 or exists(select 1 from cron.job where active)
 or exists(select 1 from pintart_private.email_transport_state where enabled or provider_configured)
 or pg_get_functiondef('pintart_private.email_transport_tick()'::regprocedure) like '%http_post%' then raise exception 'isolated inert laboratory required';end if;
 select user_id into actor from pintart_private.admins where user_id is not null limit 1;
 select id into sess from auth.sessions where user_id=actor limit 1;
 if sess is null then sess:=gen_random_uuid();insert into auth.sessions(id,user_id,created_at,updated_at,aal) values(sess,actor,now(),now(),'aal2');end if;
 claims:=jsonb_build_object('sub',actor,'role','authenticated','aal','aal2','session_id',sess,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',extract(epoch from now())::bigint)))::text;
 perform set_config('request.jwt.claim.sub',actor::text,true);perform set_config('request.jwt.claims',claims,true);
 z:=public.pintart_academy('','admin_invite_test','{}');
 if z->>'can_send'<>'false' or z->>'ready'<>'false' or exists(select 1 from pintart_private.email_test_outbox) then raise exception 'disabled transport queued mail';end if;
 update pintart_private.email_transport_state set enabled=true,provider_configured=true where id=1;
 z:=public.pintart_academy('','admin_invite_test_status','{}');
 if z->>'can_send'<>'true' or z->>'recipient'<>'pintartesmalteriaa@gmail.com' then raise exception 'eligible preview absent';end if;
 preview:=z->>'message';
 if strpos(preview,'TESTE FICTÍCIO')=0 or strpos(preview,'https://pintart-seven.vercel.app/cliente')=0 or strpos(preview,'PTA-')=0 then raise exception 'test message invalid';end if;
 -- No caller-supplied recipient, student or body is accepted.
 z:=public.pintart_academy('','admin_invite_test','{"recipient":"example@example.com","message":"other"}');
 if z->'last'->>'status'<>'queued' or z->>'can_send'<>'false' or current_setting('pintart.academy_dispatch_requested',true)<>'yes' then raise exception 'test not queued or dispatch not requested';end if;
 perform public.pintart_academy('','admin_invite_test','{}');
 if (select count(*) from pintart_private.email_test_outbox where kind='academy_invite_test')<>1 then raise exception 'duplicate test';end if;
 select id into strict rid from pintart_private.email_test_outbox where kind='academy_invite_test' and recipient='pintartesmalteriaa@gmail.com';
 begin
  insert into pintart_private.email_test_outbox(kind,recipient,requested_by) values('academy_invite_test','outside@example.com',actor);
  raise exception 'external recipient accepted';
 exception when check_violation then null;end;
 -- The actual worker contract claims, renders and finishes; no HTTP provider call.
 update pintart_private.email_transport_state set token_hash=sha256(convert_to(challenge,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 z:=public.pintart_email_transport('claim',jsonb_build_object('challenge',challenge,'configured',true,'daily_pdf',true,'receipt_pdf',true,'attachment_combined',true));
 if z->>'authorized'<>'true' or not (z->'ids' ? rid::text) then raise exception 'worker claim missing';end if;
 z:=public.pintart_email_transport('payload',jsonb_build_object('id',rid));
 payload:=z->'payload';
 if z->>'ok'<>'true' or payload->'to'->0->>'email'<>'pintartesmalteriaa@gmail.com' or payload->>'textContent' is distinct from preview or payload->>'subject'<>'Pintart | TESTE FICTÍCIO de convite de aluna' or payload ? 'attachment' or payload ? 'cc' or payload ? 'bcc' then raise exception 'wrong delivery payload';end if;
 z:=public.pintart_email_transport('finish',jsonb_build_object('id',rid,'outcome','accepted','status_code',201));
 if z->>'ok'<>'true' then raise exception 'finish failed';end if;
 perform set_config('request.jwt.claims',claims,true);
 z:=public.pintart_academy('','admin_invite_test_status','{}');
 if z->'last'->>'status'<>'accepted' or z->'last'->>'http_status'<>'201' or z->>'can_send'<>'false' then raise exception 'admin status or cooldown incorrect';end if;
 if exists(select 1 from pintart_core.clients) or exists(select 1 from pintart_core.appointments) or exists(select 1 from pintart_private.academy_enrollments) or exists(select 1 from pintart_core.ledger_entries) then raise exception 'synthetic mail modified business data';end if;
 -- Accepted tests are preserved in the private operational archive and not requeued.
 archive:=public.pintart_operational_backup();
 if jsonb_array_length(archive#>'{records,email_test_outbox}')<>1 or archive#>>'{records,email_test_outbox,0,status}'<>'accepted' then raise exception 'test history absent in backup';end if;
 delete from pintart_private.email_test_outbox where id=rid;
 insert into pintart_private.email_test_outbox select * from jsonb_populate_recordset(null::pintart_private.email_test_outbox,archive#>'{records,email_test_outbox}');
 restored:=public.pintart_operational_backup();
 if archive#>'{records,email_test_outbox}' is distinct from restored#>'{records,email_test_outbox}' then raise exception 'test history recovery mismatch';end if;
 z:=public.pintart_academy('','admin_invite_test','{}');
 if z->'last'->>'status'<>'accepted' or (select count(*) from pintart_private.email_test_outbox)<>1 then raise exception 'restoration requeued already delivered test';end if;
 perform set_config('request.jwt.claims',(claims::jsonb||'{"aal":"aal1"}'::jsonb)::text,true);
 begin perform public.pintart_academy('','admin_invite_test','{}');raise exception 'AAL1 test allowed';exception when insufficient_privilege then null;end;
 if has_function_privilege('anon','pintart_private.academy_invite_test(boolean)','execute') or has_function_privilege('authenticated','pintart_private.academy_invite_wakeup()','execute') then raise exception 'private helpers exposed';end if;
end $test$;
rollback;
select 'academy_invite_delivery_fixture_passed' result;
