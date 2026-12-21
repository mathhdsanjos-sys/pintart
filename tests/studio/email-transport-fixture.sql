-- Exercise real role checks and dispatch state machine with rollback only. It
-- never calls the external provider or pg_net; fake addresses never leave SQL.
do $test$
declare actor uuid;sid uuid;claims text;q jsonb;rid uuid;nonce text:=repeat('a',64);denied boolean;old_count int;dailyid uuid;d date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 select s.user_id,s.id into strict actor,sid from auth.sessions s join pintart_private.admins a on a.user_id=s.user_id where s.aal='aal2' order by s.updated_at desc limit 1;
 claims:=jsonb_build_object('sub',actor,'role','authenticated','aal','aal2','session_id',sid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text;
 select count(*) into old_count from pintart_private.email_test_outbox;
 begin
 update pintart_private.email_transport_state set provider_configured=false,enabled=false,last_checked_at=now(),token_hash=sha256(convert_to(nonce,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 execute 'set local role authenticated';perform set_config('request.jwt.claims',claims,true);
 denied:=false;begin perform public.pintart_email_test_request('test@example.com',true);exception when invalid_parameter_value then denied:=true;end;if not denied then raise exception 'Test allowed without configured key';end if;
 denied:=false;begin perform public.pintart_email_transport_config(true);exception when invalid_parameter_value then denied:=true;end;if not denied then raise exception 'Activation before key';end if;
 execute 'reset role';execute 'set local role service_role';perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 q:=public.pintart_email_transport('claim',jsonb_build_object('challenge',repeat('b',64),'configured',true));
 if q->>'authorized'<>'false' then raise exception 'Invalid challenge accepted';end if;
 q:=public.pintart_email_transport('claim',jsonb_build_object('challenge',nonce,'configured',true));
 if q->>'authorized'<>'true' or q->'ids'<>'[]'::jsonb then raise exception 'Paused transport sent messages';end if;
 q:=public.pintart_email_transport('claim',jsonb_build_object('challenge',nonce,'configured',true));
 if q->>'authorized'<>'false' then raise exception 'Challenge reused';end if;
 execute 'reset role';execute 'set local role authenticated';perform set_config('request.jwt.claims',claims,true);
 denied:=false;begin perform public.pintart_email_transport_config(true);exception when invalid_parameter_value then denied:=true;end;if not denied then raise exception 'Activation without provider-accepted test';end if;
 denied:=false;begin perform public.pintart_email_test_request('test@example.com',false);exception when invalid_parameter_value then denied:=true;end;if not denied then raise exception 'Missing confirmation';end if;
 q:=public.pintart_email_test_request('pintart-fixture@example.com',true);rid:=(q->>'id')::uuid;
 denied:=false;begin perform public.pintart_email_transport('payload',jsonb_build_object('id',rid));exception when insufficient_privilege then denied:=true;end;if not denied then raise exception 'Staff accessed worker RPC';end if;
 execute 'reset role';update pintart_private.email_transport_state set token_hash=sha256(convert_to(nonce,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 execute 'set local role service_role';perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 q:=public.pintart_email_transport('claim',jsonb_build_object('challenge',nonce,'configured',true));
 if not q->'ids' @> jsonb_build_array(rid) then raise exception 'Paused transport could not process explicit test';end if;
 q:=public.pintart_email_transport('payload',jsonb_build_object('id',rid));
 if q#>>'{payload,to,0,email}'<>'pintart-fixture@example.com' or q#>>'{payload,subject}'<>'Pintart | Teste de notificações' or q#>>'{payload,headers,idempotencyKey}'<>rid::text then raise exception 'Test payload invalid';end if;
 q:=public.pintart_email_transport('finish',jsonb_build_object('id',rid,'outcome','accepted','status_code',201));
 if q->>'ok'<>'true' then raise exception 'Accepted status not recorded';end if;
 q:=public.pintart_email_transport('finish',jsonb_build_object('id',rid,'outcome','failed','status_code',400));
 if q->>'ok'<>'false' then raise exception 'Terminal status overwritten';end if;
 execute 'reset role';execute 'set local role authenticated';perform set_config('request.jwt.claims',claims,true);
 q:=public.pintart_email_status();
 if q->>'test_accepted_recently'<>'true' or not exists(select 1 from jsonb_array_elements(q->'tests') x where x->>'id'=rid::text and x->>'status'='accepted') then raise exception 'Test evidence absent';end if;
 q:=public.pintart_email_transport_config(true);if q->>'enabled'<>'true' then raise exception 'Activation failed';end if;
 perform public.pintart_daily_summary_email_config(true,'pintart-fixture@example.com',true);
 execute 'reset role';perform pintart_private.relationship_report(d,true);
 select id into strict dailyid from pintart_private.email_test_outbox where kind='daily_summary' and recipient='pintart-fixture@example.com';
 update pintart_private.email_transport_state set token_hash=sha256(convert_to(nonce,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 execute 'set local role service_role';perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 q:=public.pintart_email_transport('claim',jsonb_build_object('challenge',nonce,'configured',true));
 if not q->'ids' @> jsonb_build_array(dailyid) then raise exception 'Daily summary not claimed';end if;
 q:=public.pintart_email_transport('payload',jsonb_build_object('id',dailyid));
 if q#>>'{payload,to,0,email}'<>'pintart-fixture@example.com' or q#>>'{payload,subject}' not like 'Pintart | Resumo diário%' or q#>>'{payload,textContent}' not like '%Por forma de pagamento:%' then raise exception 'Daily email payload invalid';end if;
 perform public.pintart_email_transport('finish',jsonb_build_object('id',dailyid,'outcome','accepted','status_code',201));
 execute 'reset role';execute 'set local role authenticated';perform set_config('request.jwt.claims',claims,true);
 q:=public.pintart_relationship_admin('daily_list','{}');if q->>'email_enabled'<>'true' or not exists(select 1 from jsonb_array_elements(q->'email_events') x where x->>'status'='accepted') then raise exception 'Daily email audit absent';end if;
  q:=public.pintart_email_transport_config(false);if q->>'enabled'<>'false' then raise exception 'Pause failed';end if;
 q:=public.pintart_operational_backup();if q->>'schemaVersion'<>'10' or not exists(select 1 from jsonb_array_elements(q#>'{records,email_test_outbox}') x where x->>'id'=rid::text) then raise exception 'Test audit missing from backup';end if;
 execute 'reset role';if has_table_privilege('anon','pintart_private.email_test_outbox','SELECT') or has_table_privilege('authenticated','pintart_private.email_transport_state','SELECT') then raise exception 'Private transport exposed';end if;
 raise exception 'rollback' using errcode='P0004';
 exception when sqlstate 'P0004' then null;end;
 if (select count(*) from pintart_private.email_test_outbox)<>old_count then raise exception 'Fixture data retained';end if;
end $test$;
select 'pintart_email_transport_fixture_passed' as result;
