-- Synthetic fixtures; no real account impersonation, no network calls.
-- Whole transaction is rolled back, including the test recipient and attempts.
begin;
do $fixture$
declare actor uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
 target text:=gen_random_uuid()::text||'@example.com'; claims text; month text:='2001-01'; m date:=date '2001-01-01';
 ver integer; exp uuid:=gen_random_uuid(); generated uuid:=gen_random_uuid(); other_exp uuid:=gen_random_uuid(); other_event uuid:=gen_random_uuid(); legacy_event uuid:=gen_random_uuid();
 snap text:=encode(extensions.digest(convert_to(gen_random_uuid()::text,'UTF8'),'sha256'),'hex'); other_snap text:=encode(extensions.digest(convert_to(gen_random_uuid()::text,'UTF8'),'sha256'),'hex');
 hash text:=repeat('b',64); request jsonb; result jsonb; eid uuid;
begin
 if exists(select 1 from pintart_core.clients) or exists(select 1 from cron.job where active)
  or exists(select 1 from pintart_private.email_transport_state where enabled or provider_configured) then
   raise exception 'Fixture requires an empty isolated lab with no active cron or transport.';
 end if;
 -- Simulate a configured transport for queue validation; no worker, no credentials, no commit.
 update pintart_private.email_transport_state set enabled=true,provider_configured=true,last_checked_at=now() where id=1;
 select version into strict ver from pintart_private.state_head where id=1;
 insert into auth.users(id,email,email_confirmed_at,role,aud)
 values(actor,'accounting-fixture-'||actor::text||'@example.invalid',now(),'authenticated','authenticated'),
 (outsider,'accounting-fixture-'||outsider::text||'@example.invalid',now(),'authenticated','authenticated');
 insert into pintart_private.admins(email,user_id) values('accounting-fixture-'||actor::text||'@example.invalid',actor);
 insert into pintart_private.receipts(id,receipt_no,client_id,service_id,client_name,service_name,issuer_name,issuer_professional,issuer_document,payment_date,amount,payment_method,note,issued_by)
 overriding system value values(gen_random_uuid(),9223372036854775000,'fixture-combined-c','fixture-service','Cliente Fictícia','Procedimento Fictício','Pintart','Profissional','NOT_INCLUDED','2001-01-04',100.25,'Pix','NOT_INCLUDED',actor);
 claims:=jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider,'role','authenticated','aal','aal2')::text,true);
 begin perform public.pintart_accounting_email('status',jsonb_build_object('month',month));raise exception 'non-admin access accepted';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal1')::text,true);
 begin perform public.pintart_accounting_email('status',jsonb_build_object('month',month));raise exception 'AAL1 access accepted';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claims',claims,true);
 begin perform public.pintart_accounting_email('configure',jsonb_build_object('month',month,'enabled',true,'recipient',target,'repeat',target,'confirmed',false));raise exception 'unconfirmed config';exception when invalid_parameter_value then null;end;
 begin perform public.pintart_accounting_email('configure',jsonb_build_object('month',month,'enabled',true,'recipient',target,'repeat','wrong@example.com','confirmed',true));raise exception 'mismatched confirmation';exception when invalid_parameter_value then null;end;
 result:=public.pintart_accounting_email('configure',jsonb_build_object('month',month,'enabled',true,'recipient',target,'repeat',target,'confirmed',true));
 if result->>'recipient'<>target then raise exception 'recipient setup failed';end if;
 request:=jsonb_build_object('month',month,'expected_email',target,'confirmed',true,'version',ver);
 result:=public.pintart_finance_accounting('prepare',jsonb_build_object('format','attendance_pdf','month',month,'version',ver));
 if result->>'format'<>'attendance_pdf' or result->'attachments'<>'[]'::jsonb or result->'events'<>'[]'::jsonb
  or result->'payload' ? 'settings' or result->'payload' ? 'clients'
  or jsonb_typeof(result#>'{payload,appointments}')<>'array' or result#>>'{payload,receipts,0,receipt_no}'<>'9223372036854775000' or (result#>>'{payload,receipts,0,amount}')::numeric<>100.25 or (result#>'{payload,receipts}')::text like '%NOT_INCLUDED%' then raise exception 'summary projection invalid';end if;
 result:=public.pintart_finance_accounting('prepare',jsonb_build_object('format','attendance_pdf','from','2001-01-03','to','2001-01-05','version',ver));
 if result->>'from'<>'2001-01-03' or result->>'to'<>'2001-01-05' then raise exception 'custom period failed';end if;
 result:=public.pintart_accounting_email('authorize',request);
 if result->'ok' is distinct from 'true'::jsonb then raise exception 'authorized status failed';end if;
 begin perform public.pintart_accounting_email('authorize',request||jsonb_build_object('expected_email','wrong@example.com'));raise exception 'wrong recipient accepted';exception when invalid_parameter_value then null;end;
 begin perform public.pintart_accounting_email('authorize',request||jsonb_build_object('version',ver+1));raise exception 'stale version accepted';exception when serialization_failure then null;end;
 begin perform public.pintart_accounting_email('reserve',request||jsonb_build_object('event_id',generated,'sha256',hash,'size',100));raise exception 'unaudited file accepted';exception when invalid_parameter_value then null;end;
 insert into pintart_private.finance_export_events(id,export_id,action,actor,actor_email,format,period_from,period_to,state_version,snapshot_hash,metadata) values
 (gen_random_uuid(),exp,'prepared',actor,'fixture@example.invalid','attendance_pdf',m,(m+interval '1 month - 1 day')::date,ver,snap,'{}'),
 (generated,exp,'generated',actor,'fixture@example.invalid','attendance_pdf',m,(m+interval '1 month - 1 day')::date,ver,snap,jsonb_build_object('artifact_sha256',hash,'artifact_bytes',100));
 request:=request||jsonb_build_object('event_id',generated,'sha256',hash,'size',100);
 -- Old ZIP prepared/generated artifacts cannot be sent anymore.
 insert into pintart_private.finance_export_events(id,export_id,action,actor,actor_email,format,period_from,period_to,state_version,snapshot_hash,metadata) values
 (legacy_event,gen_random_uuid(),'generated',actor,'fixture@example.invalid','package',m,(m+interval '1 month - 1 day')::date,ver,repeat('9',64),jsonb_build_object('artifact_sha256',hash,'artifact_bytes',100));
 begin perform public.pintart_accounting_email('reserve',request||jsonb_build_object('event_id',legacy_event));raise exception 'ZIP send accepted';exception when invalid_parameter_value then null;end;
 begin perform public.pintart_accounting_email('reserve',request||jsonb_build_object('sha256',repeat('c',64)));raise exception 'changed hash accepted';exception when invalid_parameter_value then null;end;
 result:=public.pintart_accounting_email('reserve',request);eid:=(result->>'id')::uuid;
 if result->'send' is distinct from 'true'::jsonb or result->>'recipient'<>target or eid is null then raise exception 'reservation failed';end if;
 result:=public.pintart_accounting_email('reserve',request);
 if result->'send' is distinct from 'false'::jsonb or result->>'id'<>eid::text then raise exception 'duplicate send';end if;
 begin perform public.pintart_accounting_email('configure',jsonb_build_object('month',month,'enabled',false,'confirmed',true));raise exception 'changed recipient during sending';exception when invalid_parameter_value then null;end;
 perform set_config('request.jwt.claims',jsonb_build_object('role','service_role')::text,true);
 result:=public.pintart_email_transport('payload',jsonb_build_object('id',eid));
 if result->'ok' is distinct from 'false'::jsonb then raise exception 'scheduled worker exposed accounting payload';end if;
 result:=public.pintart_email_transport('finish',jsonb_build_object('id',eid,'outcome','accepted','status_code',201));
 if result->'ok' is distinct from 'true'::jsonb then raise exception 'provider result not recorded';end if;
 perform set_config('request.jwt.claims',claims,true);
 result:=public.pintart_accounting_email('status',jsonb_build_object('month',month));
 if result#>>'{rows,0,status}'<>'accepted' or result#>>'{rows,0,export_id}'<>exp::text then raise exception 'history missing';end if;
 result:=public.pintart_accounting_email('reserve',request);
 if result->'send' is distinct from 'false'::jsonb or result->>'status'<>'accepted' then raise exception 'accepted snapshot resent';end if;
 -- New snapshot: verify the preventive limit across all mail.
 insert into pintart_private.finance_export_events(id,export_id,action,actor,actor_email,format,period_from,period_to,state_version,snapshot_hash,metadata) values
 (gen_random_uuid(),other_exp,'prepared',actor,'fixture@example.invalid','attendance_pdf',m,(m+interval '1 month - 1 day')::date,ver,other_snap,'{}'),
 (other_event,other_exp,'generated',actor,'fixture@example.invalid','attendance_pdf',m,(m+interval '1 month - 1 day')::date,ver,other_snap,jsonb_build_object('artifact_sha256',hash,'artifact_bytes',100));
 insert into pintart_private.email_test_outbox(recipient,requested_by,status,attempted_at,completed_at)
 select 'quota-fixture@example.invalid',actor,'accepted',now(),now() from generate_series(1,240);
 begin perform public.pintart_accounting_email('reserve',request||jsonb_build_object('event_id',other_event));raise exception 'daily limit exceeded';exception when invalid_parameter_value then null;end;
 result:=public.pintart_accounting_email('configure',jsonb_build_object('month',month,'enabled',false,'confirmed',true));
 if result->'recipient' is distinct from 'null'::jsonb then raise exception 'configuration not removed';end if;
end $fixture$;
rollback;
select 'accounting_email_fixture_pass' as result;
