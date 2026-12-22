-- Isolated database only. Never place a real message in a live outbox.
begin;
do $test$
declare actor uuid; legacy_id uuid; prior_pdf_id uuid; pdf_id uuid; z jsonb; challenge text:=repeat('a',64);
begin
 if exists(select 1 from pintart_core.clients) or exists(select 1 from cron.job where active)
 or exists(select 1 from pintart_private.email_transport_state where enabled or provider_configured)
 or exists(select 1 from pintart_private.email_test_outbox) then raise exception 'Empty isolated lab required'; end if;
 select user_id into strict actor from pintart_private.admins where user_id is not null limit 1;
 insert into pintart_private.email_test_outbox(recipient,requested_by,status,attachment_test)
 values('pintartesmalteriaa@gmail.com',actor,'accepted',true) returning id into legacy_id;
 insert into pintart_private.email_test_outbox(recipient,requested_by,status,attachment_test,attachment_test_round)
 values('pintartesmalteriaa@gmail.com',actor,'accepted',true,2) returning id into prior_pdf_id;
 begin
  insert into pintart_private.email_test_outbox(recipient,requested_by,attachment_test,attachment_test_round)
  values('not-studio@example.invalid',actor,true,3);
  raise exception 'Unexpected recipient accepted';
 exception when check_violation then null;end;
 insert into pintart_private.email_test_outbox(recipient,requested_by,attachment_test,attachment_test_round)
 values('pintartesmalteriaa@gmail.com',actor,true,3) returning id into pdf_id;
 begin
  insert into pintart_private.email_test_outbox(recipient,requested_by,attachment_test,attachment_test_round)
  values('pintartesmalteriaa@gmail.com',actor,true,3);
  raise exception 'Duplicate validation accepted';
 exception when unique_violation then null;end;
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 update pintart_private.email_transport_state set token_hash=sha256(convert_to(challenge,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 z:=pintart_private.email_transport_service('claim',jsonb_build_object('challenge',challenge,'configured',true,'attachment_test',true));
 if z->'ids' <> '[]'::jsonb then raise exception 'Legacy worker claimed PDF test';end if;
 update pintart_private.email_transport_state set token_hash=sha256(convert_to(challenge,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 z:=pintart_private.email_transport_service('claim',jsonb_build_object('challenge',challenge,'configured',true,'attachment_test',true,'attachment_pdf',true,'attachment_combined',true));
 if z->'ids' is distinct from jsonb_build_array(pdf_id) then raise exception 'Compatible worker claim failed';end if;
 z:=pintart_private.email_transport_service('payload',jsonb_build_object('id',pdf_id));
 if z->>'attachment_test_round'<>'3' or z#>>'{payload,to,0,email}'<>'pintartesmalteriaa@gmail.com' or z#>>'{payload,subject}' not like '%PDF%' then raise exception 'Wrong PDF payload';end if;
 z:=pintart_private.email_transport_service('finish',jsonb_build_object('id',pdf_id,'outcome','accepted','status_code',201));
 if (select status from pintart_private.email_test_outbox where id=pdf_id)<>'accepted' or (select status from pintart_private.email_test_outbox where id=legacy_id)<>'accepted' or (select status from pintart_private.email_test_outbox where id=prior_pdf_id)<>'accepted' then raise exception 'History not preserved';end if;
end $test$;
rollback;
select 'combined_pdf_queue_fixture_pass' as result;
