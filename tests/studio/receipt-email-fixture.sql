-- Synthetic data only, intentionally rolled back before any worker can see it.
-- No cron invocation, no network requests, no actual admin/client impersonation.
begin;
do $fixture$
declare actor uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid(); rid uuid:=gen_random_uuid(); q jsonb; eid uuid;
 cid text:='fixture-receipt-'||gen_random_uuid()::text; target text:=gen_random_uuid()::text||'@example.com';
 test_claims text; n bigint; o pintart_private.email_test_outbox%rowtype;
begin
 if exists(select 1 from pintart_core.clients) or exists(select 1 from cron.job where active)
  or exists(select 1 from pintart_private.email_transport_state where enabled or provider_configured) then
   raise exception 'Fixture requires an empty isolated lab with no active cron or transport.';
 end if;
 -- Simulate a configured transport for queue validation; no worker, no credentials, no commit.
 update pintart_private.email_transport_state set enabled=true,provider_configured=true,last_checked_at=now() where id=1;
 insert into auth.users(id,email,email_confirmed_at,role,aud)
 values(actor,'fixture-'||actor::text||'@example.invalid',now(),'authenticated','authenticated'),
 (outsider,'fixture-'||outsider::text||'@example.invalid',now(),'authenticated','authenticated');
 insert into pintart_private.admins(email,user_id) values('fixture-'||actor::text||'@example.invalid',actor);
 insert into pintart_core.clients(id,name,email,consent,cashback,no_show_count)
 values(cid,'Cliente Fictícia',target,true,0,0);
 -- Override fixture-only sequence value; real numbering is untouched.
 insert into pintart_private.receipts(id,receipt_no,client_id,service_id,client_name,service_name,issuer_name,issuer_professional,issuer_document,payment_date,amount,payment_method,note,issued_by)
 overriding system value values(rid,9223372036854775000,cid,'fixture-service','Cliente Fictícia','Procedimento Fictício','Pintart Esmalteria','Profissional Fictícia','',current_date,100.25,'Pix','Valor sintético',actor);
 test_claims:=jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider,'role','authenticated','aal','aal2')::text,true);
 begin perform public.pintart_receipt_email('history',rid);raise exception 'non-admin access accepted';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal1')::text,true);
 begin perform public.pintart_receipt_email('queue',rid,target,true);raise exception 'AAL1 access accepted';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claims',test_claims,true);
 begin perform public.pintart_receipt_email('queue',rid,target,false);raise exception 'unconfirmed receipt accepted';exception when invalid_parameter_value then null;end;
 begin perform public.pintart_receipt_email('queue',rid,'wrong@example.com',true);raise exception 'wrong destination accepted';exception when invalid_parameter_value then null;end;
 q:=public.pintart_receipt_email('queue',rid,target,true);eid:=(q->>'id')::uuid;
 if eid is null or q#>>'{rows,0,status}'<>'queued' then raise exception 'queue failed';end if;
 q:=public.pintart_receipt_email('queue',rid,target,true);
 if q->>'id'<>eid::text or jsonb_array_length(q->'rows')<>1 then raise exception 'duplicate queue';end if;
 update pintart_private.email_test_outbox set status='sending',attempted_at=now() where id=eid returning * into o;
 -- Test only the service-role payload helper, never the scheduled claim or Brevo.
 perform set_config('request.jwt.claims',jsonb_build_object('role','service_role')::text,true);
 q:=pintart_private.receipt_email_payload(o);
 if q->'ok' is distinct from 'true'::jsonb or q#>>'{payload,to,0,email}'<>target or q#>>'{receipt_pdf,receipt_no}'<>'9223372036854775000'
  or (q#>>'{receipt_pdf,amount}')::numeric<>100.25 or q#>'{receipt_pdf}' ? 'client_id' or q#>'{receipt_pdf}' ? 'issued_by'
 then raise exception 'wrong receipt snapshot';end if;
 update pintart_core.clients set email='changed-'||target where id=cid;
 q:=pintart_private.receipt_email_payload(o);
 if q->'ok' is distinct from 'false'::jsonb or (select status from pintart_private.email_test_outbox where id=eid)<>'skipped' then raise exception 'changed email did not cancel dispatch';end if;
 update pintart_core.clients set email=target,consent=false where id=cid;
 perform set_config('request.jwt.claims',test_claims,true);
 begin perform public.pintart_receipt_email('queue',rid,target,true);raise exception 'unconsented receipt accepted';exception when invalid_parameter_value then null;end;
 update pintart_core.clients set consent=true where id=cid;
 q:=public.pintart_receipt_email('queue',rid,target,true);
 if q->>'id'=eid::text or jsonb_array_length(q->'rows')<>2 then raise exception 'explicit retry not created';end if;
 eid:=(q->>'id')::uuid;
 update pintart_private.email_test_outbox set status='sending',attempted_at=now() where id=eid returning * into o;
 update pintart_private.receipts set voided_at=now(),voided_by=actor,void_reason='Fixture cancelada' where id=rid;
 perform set_config('request.jwt.claims',jsonb_build_object('role','service_role')::text,true);
 q:=pintart_private.receipt_email_payload(o);
 if q->'ok' is distinct from 'false'::jsonb or (select status from pintart_private.email_test_outbox where id=eid)<>'skipped' then raise exception 'canceled receipt dispatched';end if;
end $fixture$;
rollback;
select 'receipt_email_fixture_pass' as result;
