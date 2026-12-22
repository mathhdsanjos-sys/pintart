-- Empty isolated homologation only. No network I/O, real contact, or committed fixture rows.
begin;
do $fixture$
declare actor uuid; sess uuid; p jsonb; z jsonb; v int; d date:=(now() at time zone 'America/Sao_Paulo')::date-2;
 rid uuid; eid uuid; secondid uuid; secondreport uuid; pdf jsonb; challenge text:=repeat('b',64);
begin
 if exists(select 1 from pintart_core.clients) or exists(select 1 from pintart_core.appointments)
 or exists(select 1 from pintart_private.email_test_outbox) or exists(select 1 from cron.job where active)
 or exists(select 1 from pintart_private.email_transport_state where enabled or provider_configured)
 then raise exception 'Empty isolated lab required';end if;
 select user_id into strict actor from pintart_private.admins where user_id is not null limit 1;
 select id into sess from auth.sessions where user_id=actor limit 1;
 if sess is null then sess:=gen_random_uuid();insert into auth.sessions(id,user_id,created_at,updated_at,aal) values(sess,actor,now(),now(),'aal2');end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2','session_id',sess,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',extract(epoch from now())::bigint)))::text,true);
 perform set_config('request.jwt.claim.sub',actor::text,true);
 z:=public.pintart_admin_state('load','{}');p:=z->'payload';v:=(z->>'version')::integer;
 p:=p||jsonb_build_object('clients',jsonb_build_array(jsonb_build_object('id','test_daily_c','name','Cliente fictícia','email','daily-fixture@example.invalid','phone','+5547990000002','birth','1990-01-01','cashback',0,'noshow',0,'consent',false,'notes','DO_NOT_EXPORT')),
 'services','[{"id":"test_daily_s","name":"Manutenção fictícia","price":100,"duration":60,"active":true}]'::jsonb,
 'appointments',jsonb_build_array(jsonb_build_object('id','test_daily_a','client','test_daily_c','service','test_daily_s','date',d,'time','14:00','duration',60,'price',100,'status','Concluído','completedAt',d,'paymentMethod','Pix','cost',0,'extras',0)),
 'ledger',jsonb_build_array(jsonb_build_object('id','test_daily_l','desc','DO_NOT_EXPORT','date',d,'type','Entrada','status','Pago','amount',100,'method','Pix','cat','Serviços','appointmentId','test_daily_a')));
 z:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));
 v:=(z->>'version')::integer;
 insert into pintart_private.receipts(id,receipt_no,client_id,service_id,client_name,service_name,issuer_name,issuer_professional,issuer_document,payment_date,amount,payment_method,note,issued_by)
 overriding system value values(gen_random_uuid(),9223372036854775000,'test_daily_c','test_daily_s','Cliente fictícia','Manutenção fictícia','Pintart Esmalteria','Profissional fictícia','',d,100,'Pix','DO_NOT_EXPORT',actor);
 update pintart_private.email_transport_state set enabled=true,provider_configured=true where id=1;
 update pintart_private.relationship_daily_config set email_enabled=true,email_recipient='pintartesmalteriaa@gmail.com',updated_by=actor where id=1;
 z:=pintart_private.relationship_report(d,true);rid:=(z->>'id')::uuid;
 if rid is null or (z#>>'{summary,received}')::numeric<>100 then raise exception 'Daily report not generated';end if;
 select snapshot into strict pdf from pintart_private.relationship_daily_pdf where report_id=rid;
 if pdf#>>'{payload,appointments,0,client_name}' is distinct from 'Cliente fictícia'
 or pdf#>>'{payload,appointments,0,time}' is distinct from '14:00'
 or pdf#>>'{payload,receipts,0,receipt_no}' is distinct from '9223372036854775000'
 or pdf::text like '%DO_NOT_EXPORT%' or pdf::text like '%daily-fixture@example.invalid%' or (pdf->>'version')::int<>v
 then raise exception 'Unexpected projection';end if;
 select id into strict eid from pintart_private.email_test_outbox where report_id=rid;
 -- Idempotent generation; snapshot is unchanged even if later data changes.
 if pintart_private.relationship_report(d,true) is not null then raise exception 'Duplicate report';end if;
 if (select count(*) from pintart_private.email_test_outbox where report_id=rid)<>1 then raise exception 'Duplicate queue';end if;
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 update pintart_private.email_transport_state set token_hash=sha256(convert_to(challenge,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 z:=pintart_private.email_transport_service('claim',jsonb_build_object('challenge',challenge,'configured',true));
 if z->'ids' @> jsonb_build_array(eid) then raise exception 'Old worker claimed PDF';end if;
 update pintart_private.email_transport_state set token_hash=sha256(convert_to(challenge,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 z:=pintart_private.email_transport_service('claim',jsonb_build_object('challenge',challenge,'configured',true,'daily_pdf',true));
 if not (z->'ids' @> jsonb_build_array(eid)) then raise exception 'PDF claim missing';end if;
 z:=pintart_private.email_transport_service('payload',jsonb_build_object('id',eid));
 if z->'daily_pdf' is distinct from pdf or z#>>'{payload,to,0,email}' is distinct from 'pintartesmalteriaa@gmail.com' then raise exception 'Invalid mail';end if;
 perform pintart_private.email_transport_service('finish',jsonb_build_object('id',eid,'outcome','accepted','status_code',201));
 if (select status from pintart_private.email_test_outbox where id=eid)<>'accepted' then raise exception 'Result not recorded';end if;
 -- Another address retains aggregate-only report.
 update pintart_private.relationship_daily_config set email_recipient='other-fixture@example.invalid' where id=1;
 z:=pintart_private.relationship_report(d+1,true);secondreport:=(z->>'id')::uuid;
 if exists(select 1 from pintart_private.relationship_daily_pdf where report_id=secondreport) then raise exception 'Detail stored for unauthorized inbox';end if;
 select id into strict secondid from pintart_private.email_test_outbox where report_id=secondreport;
 update pintart_private.email_transport_state set token_hash=sha256(convert_to(challenge,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 z:=pintart_private.email_transport_service('claim',jsonb_build_object('challenge',challenge,'configured',true,'daily_pdf',true));
 if not (z->'ids' @> jsonb_build_array(secondid)) then raise exception 'Aggregate claim missing';end if;
 z:=pintart_private.email_transport_service('payload',jsonb_build_object('id',secondid));
 if z ? 'daily_pdf' or z#>>'{payload,to,0,email}' is distinct from 'other-fixture@example.invalid' then raise exception 'External PDF leak';end if;
 update pintart_private.relationship_daily_config set email_enabled=false where id=1;
 z:=pintart_private.email_transport_service('payload',jsonb_build_object('id',secondid));
 if z->'ok' is distinct from 'false'::jsonb then raise exception 'Disabled sender not respected';end if;
 if has_table_privilege('anon','pintart_private.relationship_daily_pdf','SELECT') or has_table_privilege('authenticated','pintart_private.relationship_daily_pdf','SELECT') or has_function_privilege('anon','pintart_private.daily_attendance_snapshot(jsonb,date,integer)','EXECUTE') then raise exception 'Direct projection access exposed';end if;
end $fixture$;
rollback;
select 'daily_combined_pdf_queue_fixture_pass' as result;
