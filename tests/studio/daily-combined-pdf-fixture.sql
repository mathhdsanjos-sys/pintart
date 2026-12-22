-- Empty isolated homologation only. No network I/O, real contact, or committed fixture rows.
begin;
do $fixture$
declare actor uuid; sess uuid; claims text; p jsonb; z jsonb; v int; d date:=(now() at time zone 'America/Sao_Paulo')::date;
 rid uuid; eid uuid; oldest_id uuid; i int; unrelated uuid; confirmation uuid; pdf jsonb; archived jsonb; frozen jsonb; challenge text:=repeat('b',64); official constant text:='pintartesmalteriaa@gmail.com';
begin
 if exists(select 1 from pintart_core.clients) or exists(select 1 from pintart_core.appointments)
 or exists(select 1 from pintart_private.email_test_outbox) or exists(select 1 from cron.job where active)
 or exists(select 1 from pintart_private.email_transport_state where enabled or provider_configured)
 then raise exception 'Empty isolated lab required';end if;
 if pg_get_functiondef('pintart_private.email_transport_tick()'::regprocedure) like '%http_post%' then
  raise exception 'Transport must be the isolated stub';end if;
 create temporary table pintart_daily_dispatch_probe(id int) on commit drop;
 execute $inject$create or replace function pintart_private.email_transport_tick() returns void language plpgsql set search_path to '' as $body$ begin insert into pg_temp.pintart_daily_dispatch_probe values(1);end $body$$inject$;

 select user_id into strict actor from pintart_private.admins where user_id is not null limit 1;
 select id into sess from auth.sessions where user_id=actor limit 1;
 if sess is null then sess:=gen_random_uuid();insert into auth.sessions(id,user_id,created_at,updated_at,aal) values(sess,actor,now(),now(),'aal2');end if;
 claims:=jsonb_build_object('sub',actor,'role','authenticated','aal','aal2','session_id',sess,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',extract(epoch from now())::bigint)))::text;
 perform set_config('request.jwt.claims',claims,true);
 perform set_config('request.jwt.claim.sub',actor::text,true);
 update pintart_private.email_transport_state set enabled=true,provider_configured=true,consumed_at=now() where id=1;
 update pintart_private.relationship_daily_config set enabled=true,email_enabled=true,email_recipient=official,start_on=d-1,updated_by=actor where id=1;
 -- Even a previously accepted test cannot authorize another recipient.
 insert into pintart_private.email_test_outbox(recipient,requested_by,status,attempted_at,completed_at)
 values('other-fixture@example.invalid',actor,'accepted',now(),now());
 begin
  perform public.pintart_daily_summary_email_config(true,'other-fixture@example.invalid',true);
  raise exception 'External recipient accepted';
 exception when invalid_parameter_value then null;end;
 begin
  update pintart_private.relationship_daily_config set email_recipient='other-fixture@example.invalid' where id=1;
  raise exception 'Direct configuration escaped constraint';
 exception when check_violation then null;end;
 if pintart_private.relationship_daily_tick()<>0 then raise exception 'Empty day generated report';end if;
 z:=public.pintart_admin_state('load','{}');p:=z->'payload';v:=(z->>'version')::integer;
 p:=p||jsonb_build_object('clients',jsonb_build_array(jsonb_build_object('id','test_daily_c','name','Cliente fictícia','email','daily-fixture@example.invalid','phone','+5547990000002','birth','1990-01-01','cashback',0,'noshow',0,'consent',false,'notes','DO_NOT_EXPORT')),
 'services','[{"id":"test_daily_s","name":"Manutenção fictícia","price":100,"duration":60,"active":true}]'::jsonb,
 'appointments',jsonb_build_array(
 jsonb_build_object('id','test_daily_a','client','test_daily_c','service','test_daily_s','date',d,'time','09:00','duration',60,'price',100,'status','Concluído','completedAt',d,'paymentMethod','Pix','cost',0,'extras',0),
 jsonb_build_object('id','test_daily_b','client','test_daily_c','service','test_daily_s','date',d,'time','18:30','duration',60,'price',100,'status','Confirmado','extras',0),
 jsonb_build_object('id','test_daily_canceled','client','test_daily_c','service','test_daily_s','date',d,'time','20:00','duration',60,'price',100,'status','Pendente','extras',0),
 jsonb_build_object('id','test_daily_yesterday','client','test_daily_c','service','test_daily_s','date',d-1,'time','09:00','duration',60,'price',100,'status','Cancelado','extras',0)),
 'ledger',jsonb_build_array(jsonb_build_object('id','test_daily_l','desc','DO_NOT_EXPORT','date',d,'type','Entrada','status','Pago','amount',100,'method','Pix','cat','Serviços','appointmentId','test_daily_a')));
 z:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));
 p:=z->'payload';v:=(z->>'version')::integer;
 if pintart_private.daily_report_ready(d) or pintart_private.relationship_daily_tick()<>0 or pintart_private.relationship_report(d,true) is not null then raise exception 'Generated with open appointments';end if;
 if pintart_private.daily_report_ready(d-1) then raise exception 'Canceled-only day generated';end if;
 if exists(select 1 from pg_temp.pintart_daily_dispatch_probe) then raise exception 'Early dispatch before closure';end if;
 -- Complete the last attended procedure, resolve the last scheduled slot as canceled.
 p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when a->>'id'='test_daily_b' then a||jsonb_build_object('status','Concluído','completedAt',d,'paymentMethod','Dinheiro','cost',0) when a->>'id'='test_daily_canceled' then a||jsonb_build_object('status','Cancelado') else a end) from jsonb_array_elements(p->'appointments') a));
 p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','test_daily_l2','desc','DO_NOT_EXPORT','date',d,'type','Entrada','status','Pago','amount',100,'method','Dinheiro','cat','Serviços','appointmentId','test_daily_b')));
 z:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('appointments',p->'appointments','ledger',p->'ledger'),'remove','[]'::jsonb));p:=z->'payload';v:=(z->>'version')::integer;
 insert into pintart_private.receipts(id,receipt_no,client_id,service_id,client_name,service_name,issuer_name,issuer_professional,issuer_document,payment_date,amount,payment_method,note,issued_by)
 overriding system value values(gen_random_uuid(),9223372036854775000,'test_daily_c','test_daily_s','Cliente fictícia','Manutenção fictícia','Pintart Esmalteria','Profissional fictícia','',d,100,'Pix','DO_NOT_EXPORT',actor);
 if not pintart_private.daily_report_ready(d) then raise exception 'Completed day not ready';end if;
 if (select count(*) from pg_temp.pintart_daily_dispatch_probe)<>1 then raise exception 'Immediate dispatch not requested at finalization';end if;
 if pintart_private.relationship_daily_tick()<>1 then raise exception 'No generation when all appointments resolved';end if;
 select id into strict rid from pintart_private.relationship_daily_reports where report_date=d and automatic;
 select snapshot into strict pdf from pintart_private.relationship_daily_pdf where report_id=rid;
 if jsonb_array_length(pdf#>'{payload,appointments}')<>2 or pdf#>>'{payload,appointments,0,time}' is distinct from '09:00'
 or pdf#>>'{payload,appointments,1,time}' is distinct from '18:30'
 or pdf#>>'{payload,receipts,0,receipt_no}' is distinct from '9223372036854775000'
 or pdf::text like '%DO_NOT_EXPORT%' or pdf::text like '%daily-fixture@example.invalid%' or (pdf->>'version')::int<>v
 then raise exception 'Unexpected projection';end if;
 select id into strict eid from pintart_private.email_test_outbox where report_id=rid;
 if (select expires_at from pintart_private.email_test_outbox where id=eid) is distinct from (d+2)::timestamp at time zone 'America/Sao_Paulo' then raise exception 'Daily reservation expiry not based on local calendar';end if;
 -- Admin MFA only; never expose underlying cron logs, hashes or SQL commands.
 z:=public.pintart_relationship_admin('daily_list','{}');
 if z#>'{health,transport_enabled}' is distinct from 'true'::jsonb or z#>'{health,provider_configured}' is distinct from 'true'::jsonb or z#>>'{health,daily_cap}' is distinct from '240' or z#>'{health,jobs}' is distinct from '{}'::jsonb
 or z->'health' ? 'token_hash' or z->'health' ? 'command'
 then raise exception 'Daily monitoring payload is invalid';end if;
 if has_function_privilege('anon','pintart_private.daily_report_health()','EXECUTE') or has_function_privilege('authenticated','pintart_private.daily_report_health()','EXECUTE') then raise exception 'Direct diagnostic access';end if;
 perform set_config('request.jwt.claims',jsonb_set(claims::jsonb,'{aal}','"aal1"'::jsonb)::text,true);
 begin
  perform public.pintart_relationship_admin('daily_list','{}');
  raise exception 'Diagnostic requires MFA';
 exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claims',claims,true);
 -- Isolate a synthetic report preparation fault. The subtransaction rolls back
 -- the injected routine and unrelated queue. Neither mail leaves the database.
 begin
  execute $inject$create or replace function pintart_private.relationship_daily_tick() returns integer language plpgsql set search_path to '' as $body$ begin raise exception 'Synthetic preparation fault' using errcode='22023';end $body$$inject$;
  insert into pintart_private.email_test_outbox(kind,recipient,requested_by,expires_at)
   values('test','unrelated-fixture@example.invalid',actor,now()+interval '1 hour') returning id into unrelated;
  insert into pintart_private.email_outbox(event_key,kind,client_id,recipient_hash,appointment_id,scheduled_at,expires_at,status)
   values('health-fixture-confirmation','confirmation','test_daily_c',repeat('a',64),'test_daily_a',now(),now()+interval '1 hour','queued') returning id into confirmation;
  perform set_config('request.jwt.claims','{"role":"service_role"}',true);
  update pintart_private.email_transport_state set token_hash=sha256(convert_to(challenge,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
  z:=pintart_private.email_transport_service('claim',jsonb_build_object('challenge',challenge,'configured',true,'daily_pdf',true));
  if z->'authorized' is distinct from 'true'::jsonb or z->'ids' @> jsonb_build_array(eid) or not (z->'ids' @> jsonb_build_array(unrelated)) or not (z->'ids' @> jsonb_build_array(confirmation))
    or (select status from pintart_private.email_test_outbox where id=eid)<>'queued' then raise exception 'Fault blocked unrelated sending or claimed daily report';end if;
  raise exception 'Rollback intentional fault rehearsal' using errcode='PZ123';
 exception when sqlstate 'PZ123' then null;end;
 perform set_config('request.jwt.claims',claims,true);

 begin
  insert into pintart_private.email_test_outbox(kind,recipient,requested_by,report_id) values('daily_summary','other-fixture@example.invalid',actor,rid);
  raise exception 'External queue accepted';
 exception when check_violation then null;end;
 -- Existing worker without PDF capability cannot claim; compatible worker claims once.
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 update pintart_private.email_transport_state set token_hash=sha256(convert_to(challenge,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 z:=pintart_private.email_transport_service('claim',jsonb_build_object('challenge',challenge,'configured',true));
 if z->'ids' @> jsonb_build_array(eid) then raise exception 'Old worker claimed PDF';end if;
 update pintart_private.email_transport_state set token_hash=sha256(convert_to(challenge,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 z:=pintart_private.email_transport_service('claim',jsonb_build_object('challenge',challenge,'configured',true,'daily_pdf',true));
 if not (z->'ids' @> jsonb_build_array(eid)) then raise exception 'PDF claim missing';end if;
 -- A late booking added after claim but before payload must block dispatch.
 perform set_config('request.jwt.claims',claims,true);
 p:=jsonb_set(p,'{appointments}',(p->'appointments')||jsonb_build_array(jsonb_build_object('id','test_daily_late','client','test_daily_c','service','test_daily_s','date',d,'time','21:00','duration',60,'price',100,'status','Confirmado','extras',0)));
 z:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('appointments',p->'appointments'),'remove','[]'::jsonb));p:=z->'payload';v:=(z->>'version')::integer;
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 z:=pintart_private.email_transport_service('payload',jsonb_build_object('id',eid));
 if z->'ok' is distinct from 'false'::jsonb or not exists(select 1 from pintart_private.email_test_outbox where id=eid and status='queued' and attempted_at is null) then raise exception 'New pending slot not respected';end if;
 update pintart_private.email_transport_state set token_hash=sha256(convert_to(challenge,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 z:=pintart_private.email_transport_service('claim',jsonb_build_object('challenge',challenge,'configured',true,'daily_pdf',true));
 if z->'ids' @> jsonb_build_array(eid) then raise exception 'Report claimed before last completion';end if;
 -- Finish the actual last appointment and confirm the SAME report is refreshed.
 perform set_config('request.jwt.claims',claims,true);
 p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when a->>'id'='test_daily_late' then a||jsonb_build_object('status','Concluído','completedAt',d,'paymentMethod','Pix','cost',0) else a end) from jsonb_array_elements(p->'appointments') a));
 p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','test_daily_l3','desc','DO_NOT_EXPORT','date',d,'type','Entrada','status','Pago','amount',100,'method','Pix','cat','Serviços','appointmentId','test_daily_late')));
 z:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('appointments',p->'appointments','ledger',p->'ledger'),'remove','[]'::jsonb));v:=(z->>'version')::integer;
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 update pintart_private.email_transport_state set token_hash=sha256(convert_to(challenge,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 z:=pintart_private.email_transport_service('claim',jsonb_build_object('challenge',challenge,'configured',true,'daily_pdf',true));
 if not (z->'ids' @> jsonb_build_array(eid)) then raise exception 'Last completed, report not claimed';end if;
 z:=pintart_private.email_transport_service('payload',jsonb_build_object('id',eid));
 if z#>>'{payload,to,0,email}' is distinct from official
 or jsonb_array_length(z#>'{daily_pdf,payload,appointments}')<>3 or (z#>>'{daily_pdf,version}')::int<>v
 or z#>>'{daily_pdf,payload,appointments,2,time}' is distinct from '21:00' or z::text like '%DO_NOT_EXPORT%' or z#>>'{payload,textContent}' not like '%após o encerramento dos atendimentos%' then raise exception 'Invalid refreshed mail';end if;
 perform pintart_private.email_transport_service('finish',jsonb_build_object('id',eid,'outcome','accepted','status_code',201));
 if (select status from pintart_private.email_test_outbox where id=eid)<>'accepted' or pintart_private.relationship_daily_tick()<>0
 or (select count(*) from pintart_private.email_test_outbox where report_id=rid)<>1 then raise exception 'Duplicate or missing result';end if;
 if (select count(*) from pg_temp.pintart_daily_dispatch_probe)<>2 then raise exception 'New last slot did not re-request dispatch';end if;
 -- Recover a historical PDF projection from the new operational backup, not
 -- from today's state. Keep the original receipt and e-mail history intact.
 perform set_config('request.jwt.claims',claims,true);
 archived:=public.pintart_operational_backup();
 select to_jsonb(t) into strict frozen from pintart_private.relationship_daily_pdf t where report_id=rid;
 if (archived->>'schemaVersion')::int<>11 or (archived#>>'{counts,relationship_daily_pdf}')::int<>1
 or archived#>'{records,relationship_daily_pdf,0}' is distinct from frozen then raise exception 'Daily PDF absent from operational backup';end if;
 delete from pintart_private.relationship_daily_pdf where report_id=rid;
 insert into pintart_private.relationship_daily_pdf
 select * from jsonb_populate_record(null::pintart_private.relationship_daily_pdf,archived#>'{records,relationship_daily_pdf,0}');
 if (select to_jsonb(t) from pintart_private.relationship_daily_pdf t where report_id=rid) is distinct from frozen
 or (select status from pintart_private.email_test_outbox where id=eid)<>'accepted'
 then raise exception 'Historical PDF recovery mismatch or delivery history changed';end if;
 -- Historical search persists each generation, including past manual reports,
 -- with bounded pages and exact-date/range filters. No additional queued mails.
 for i in 1..35 loop
  z:=pintart_private.relationship_report(d-i,false);
  if i=35 then oldest_id:=(z->>'id')::uuid;end if;
 end loop;
 z:=public.pintart_relationship_admin('daily_list','{}');
 if (z->>'history_total')::int<>36 or jsonb_array_length(z->'rows')<>30 or z#>>'{latest,id}'<>rid::text then raise exception 'History count or first page wrong';end if;
 z:=public.pintart_relationship_admin('daily_list',jsonb_build_object('offset',30));
 if jsonb_array_length(z->'rows')<>6 or z#>>'{rows,5,id}'<>oldest_id::text then raise exception 'Second page missing older reports';end if;
 z:=public.pintart_relationship_admin('daily_list',jsonb_build_object('from',d-35,'to',d-35,'offset',0));
 if (z->>'history_total')::int<>1 or z#>>'{rows,0,id}'<>oldest_id::text or z#>'{rows,0,pdf_available}' is distinct from 'true'::jsonb or z#>>'{latest,id}'<>rid::text then raise exception 'Date filter or latest mismatch';end if;
 z:=public.pintart_relationship_admin('daily_detail',jsonb_build_object('id',rid));
 if z->'snapshot' is distinct from frozen->'snapshot' or z#>>'{row,id}'<>rid::text then raise exception 'Historic PDF mismatch';end if;
 z:=public.pintart_relationship_admin('daily_detail',jsonb_build_object('id',oldest_id));
 if z#>>'{snapshot,from}'<>(d-35)::text or z#>>'{snapshot,format}'<>'attendance_pdf' then raise exception 'Manual summary did not retain PDF';end if;
 if (select count(*) from pintart_private.email_test_outbox where kind='daily_summary')<>1 then raise exception 'History created more mail';end if;
 begin
  perform public.pintart_relationship_admin('daily_list',jsonb_build_object('from',d,'to',d-1));
  raise exception 'Invalid date interval accepted';
 exception when invalid_parameter_value then null;end;
 perform set_config('request.jwt.claims',jsonb_set(claims::jsonb,'{aal}','"aal1"'::jsonb)::text,true);
 begin
  perform public.pintart_relationship_admin('daily_detail',jsonb_build_object('id',rid));
  raise exception 'Historical PDF accessible without MFA';
 exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claims',claims,true);
 if has_function_privilege('anon','pintart_private.kick_daily_after_closure(jsonb)','EXECUTE') or has_function_privilege('authenticated','pintart_private.kick_daily_after_closure(jsonb)','EXECUTE') then raise exception 'Dispatch helper exposed';end if;
 if has_table_privilege('anon','pintart_private.relationship_daily_pdf','SELECT') or has_table_privilege('authenticated','pintart_private.relationship_daily_pdf','SELECT')
 or has_function_privilege('anon','pintart_private.daily_report_ready(date)','EXECUTE') or has_function_privilege('anon','pintart_private.daily_attendance_snapshot(jsonb,date,integer)','EXECUTE') then raise exception 'Direct projection access exposed';end if;
end $fixture$;
rollback;
select 'daily_after_last_appointment_fixture_pass' as result;
