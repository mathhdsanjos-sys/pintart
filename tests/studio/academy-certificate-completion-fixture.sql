-- Isolated empty homologation only. No network; every fixture row rolls back.
begin;
do $test$
declare actor uuid; sess uuid; claims text; p jsonb; z jsonb; c uuid; c2 uuid; m uuid; l1 uuid; l2 uuid; optional_l uuid; rid uuid; ridb uuid; rid2 uuid; token_a text; token_b text; code text; code2 text; o pintart_private.email_outbox%rowtype; o2 pintart_private.email_outbox%rowtype; msg jsonb; cert jsonb; challenge text; archive jsonb; restored jsonb;
begin
 if exists(select 1 from pintart_core.clients) or exists(select 1 from cron.job where active) or exists(select 1 from pintart_private.email_transport_state where enabled or provider_configured) then raise exception 'isolated empty lab required';end if;
 select user_id into actor from pintart_private.admins where user_id is not null limit 1;
 select id into sess from auth.sessions where user_id=actor limit 1;
 if sess is null then sess:=gen_random_uuid();insert into auth.sessions(id,user_id,created_at,updated_at,aal) values(sess,actor,now(),now(),'aal2');end if;
 claims:=jsonb_build_object('sub',actor,'role','authenticated','aal','aal2','session_id',sess,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',extract(epoch from now())::bigint)))::text;
 perform set_config('request.jwt.claim.sub',actor::text,true);perform set_config('request.jwt.claims',claims,true);
 z:=public.pintart_admin_state('load','{}');p:=z->'payload';
 p:=p||jsonb_build_object('clients','[{"id":"academy_fixture_a","name":"Aluna fictícia","phone":"+5547990000011","birth":"1990-01-01","email":"academy-a@example.com","cashback":0,"noshow":0,"consent":true,"emailNotifications":true},{"id":"academy_fixture_b","name":"Aluna sem autorização de e-mail","phone":"+5547990000012","birth":"1991-01-01","email":"academy-b@example.com","cashback":0,"noshow":0,"consent":false,"emailNotifications":false}]'::jsonb);
 perform public.pintart_admin_state('save',jsonb_build_object('version',(z->>'version')::int,'patch',p,'remove','[]'::jsonb));
 p:='{"title":"Curso fictício de conclusão","hours":2,"threshold":25,"instructor":"Instrutora fictícia","position":1,"active":true}'::jsonb;
 c:=(public.pintart_academy('','admin_course',p)->>'id')::uuid;
 c2:=(public.pintart_academy('','admin_course',p||'{"title":"Segundo curso fictício","position":2}'::jsonb)->>'id')::uuid;
 if (select threshold from pintart_private.academy_courses where id=c)<>100 then raise exception 'legacy threshold not enforced';end if;
 token_a:=public.pintart_phone_login('+5547990000011','1990-01-01')->>'token';
 token_b:=public.pintart_phone_login('+5547990000012','1991-01-01')->>'token';
 if token_a is null or token_b is null then raise exception 'fixture login failed';end if;
 rid:=(public.pintart_academy('','admin_enroll',jsonb_build_object('course',c,'client','academy_fixture_a','active',true))->>'id')::uuid;
 ridb:=(public.pintart_academy('','admin_enroll',jsonb_build_object('course',c,'client','academy_fixture_b','active',true))->>'id')::uuid;
 rid2:=(public.pintart_academy('','admin_enroll',jsonb_build_object('course',c2,'client','academy_fixture_a','active',true))->>'id')::uuid;
 z:=public.pintart_academy(token_a,'detail',jsonb_build_object('course',c));
 if z->'certificate' is distinct from 'null'::jsonb then raise exception 'empty course certificate';end if;
 begin perform public.pintart_academy('','admin_certificate',jsonb_build_object('course',c,'id',rid));raise exception 'premature certificate exposed';exception when invalid_parameter_value then null;end;
 m:=(public.pintart_academy('','admin_module',jsonb_build_object('course',c,'title','Módulo','position',1,'active',true))->>'id')::uuid;
 l1:=(public.pintart_academy('','admin_lesson',jsonb_build_object('course',c,'module',m,'title','Primeira aula','position',1,'required',true,'active',true))->>'id')::uuid;
 l2:=(public.pintart_academy('','admin_lesson',jsonb_build_object('course',c,'module',m,'title','Segunda aula','position',2,'required',true,'active',true))->>'id')::uuid;
 optional_l:=(public.pintart_academy('','admin_lesson',jsonb_build_object('course',c,'module',m,'title','Aula complementar','position',3,'required',false,'active',true))->>'id')::uuid;
 z:=public.pintart_academy(token_a,'complete',jsonb_build_object('course',c,'lesson',l1));
 if z#>>'{progress,percent}'<>'50' or z->'certificate' is distinct from 'null'::jsonb or exists(select 1 from pintart_private.email_outbox where kind='academy_certificate') then raise exception 'premature issuance or mailing';end if;
 z:=public.pintart_academy(token_a,'complete',jsonb_build_object('course',c,'lesson',l2));
 cert:=z->'certificate';code:=cert->>'code';
 if z#>>'{progress,percent}'<>'100' or code is null or code !~ '^[0-9a-f-]{36}$' then raise exception 'missing completion certificate';end if;
 if (select count(*) from pintart_private.academy_certificates)<>1 or (select count(*) from pintart_private.email_outbox where kind='academy_certificate')<>1 then raise exception 'missing certificate queue';end if;
 select * into strict o from pintart_private.email_outbox where event_key='academy_certificate:'||rid::text;
 msg:=pintart_private.email_payload(o);
 if msg->'to'->0->>'email'<>'academy-a@example.com' or strpos(msg->>'textContent',code)=0
 or strpos(msg->>'textContent','?certificado=1')=0 or not (msg->'tags' @> '["academy_certificate"]'::jsonb) or pintart_private.academy_certificate_snapshot(o) is distinct from cert then raise exception 'certificate payload mismatch';end if;
 if public.pintart_academy('','verify',jsonb_build_object('code',code,'student',cert->>'student'))->>'valid'<>'true' then raise exception 'certificate validation failed';end if;
 if public.pintart_academy('','verify',jsonb_build_object('code',pintart_private.academy_student_code('academy_fixture_a'),'student',cert->>'student'))->>'valid'<>'false' then raise exception 'student code validated as certificate';end if;
 z:=public.pintart_academy(token_a,'complete',jsonb_build_object('course',c,'lesson',l2));
 if z->'certificate' is distinct from cert or (select count(*) from pintart_private.email_outbox where kind='academy_certificate')<>1 then raise exception 'duplicate issuance';end if;
 z:=public.pintart_academy('','admin_certificate',jsonb_build_object('course',c,'id',rid));
 if z->'certificate' is distinct from cert or z->>'email_status'<>'queued' then raise exception 'admin certificate unavailable';end if;
 begin perform public.pintart_academy('','admin_certificate',jsonb_build_object('course',c2,'id',rid));raise exception 'wrong course served';exception when insufficient_privilege then null;end;
 z:=public.pintart_academy(token_b,'detail',jsonb_build_object('course',c));
 if z->'certificate' is distinct from 'null'::jsonb then raise exception 'other client certificate exposed';end if;
 perform public.pintart_academy(token_b,'complete',jsonb_build_object('course',c,'lesson',l1));
 z:=public.pintart_academy(token_b,'complete',jsonb_build_object('course',c,'lesson',l2));
 if z->'certificate'->>'code' is null or z->'certificate'->>'code'=code or exists(select 1 from pintart_private.email_outbox where event_key='academy_certificate:'||ridb::text) then raise exception 'unconsented delivery or duplicate code';end if;
 -- The same student must complete another course independently.
 m:=(public.pintart_academy('','admin_module',jsonb_build_object('course',c2,'title','Módulo','position',1,'active',true))->>'id')::uuid;
 l1:=(public.pintart_academy('','admin_lesson',jsonb_build_object('course',c2,'module',m,'title','Aula única','position',1,'required',true,'active',true))->>'id')::uuid;
 z:=public.pintart_academy(token_a,'complete',jsonb_build_object('course',c2,'lesson',l1));code2:=z->'certificate'->>'code';
 if code2 is null or code2=code then raise exception 'course certificate is not distinct';end if;
 select * into strict o2 from pintart_private.email_outbox where event_key='academy_certificate:'||rid2::text;
 update pintart_core.clients set email='updated@example.com' where id='academy_fixture_a';
 if pintart_private.email_payload(o2) is not null then raise exception 'stale email accepted';end if;
 update pintart_core.clients set email='academy-a@example.com' where id='academy_fixture_a';
 -- The old worker must never claim certificates. No HTTP/provider request occurs.
 challenge:=repeat('a',64);
 update pintart_private.email_transport_state set enabled=true,token_hash=sha256(convert_to(challenge,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 z:=public.pintart_email_transport('claim',jsonb_build_object('challenge',challenge,'configured',true));
 if z->>'authorized'<>'true' or exists(select 1 from pintart_private.email_outbox where kind='academy_certificate' and status<>'queued') then raise exception 'legacy worker claimed certificate';end if;
 challenge:=repeat('b',64);
 update pintart_private.email_transport_state set token_hash=sha256(convert_to(challenge,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 z:=public.pintart_email_transport('claim',jsonb_build_object('challenge',challenge,'configured',true,'certificate_pdf',true));
 if not (z->'ids' @> jsonb_build_array(o.id::text)) then raise exception 'certificate worker claim missing';end if;
 z:=public.pintart_email_transport('payload',jsonb_build_object('id',o.id));
 if z->>'ok'<>'true' or z->'certificate_pdf' is distinct from cert or z->'payload' is distinct from msg then raise exception 'worker certificate snapshot mismatch';end if;
 perform public.pintart_email_transport('finish',jsonb_build_object('id',o.id,'outcome','accepted','status_code',201));
 update pintart_private.email_transport_state set enabled=false,provider_configured=false where id=1;
 perform set_config('request.jwt.claims',claims,true);
 z:=public.pintart_academy('','admin_certificate_email',jsonb_build_object('course',c,'id',rid));
 if z->>'email_status'<>'accepted' or (select count(*) from pintart_private.email_outbox where event_key=o.event_key)<>1 then raise exception 'duplicate attempted delivery';end if;
 -- Operational backup preservation and a no-resend recovery rehearsal.
 archive:=public.pintart_operational_backup();
 if jsonb_array_length(archive#>'{records,academy_certificates}')<>3 then raise exception 'certificate archive incomplete';end if;
 if exists(select 1 from jsonb_array_elements(archive#>'{records,email_outbox}') x where x ? 'recipient_hash' or x ? 'request_id') then raise exception 'private mail transport exposed';end if;
 delete from pintart_private.email_outbox where kind='academy_certificate';
 delete from pintart_private.academy_certificates;
 insert into pintart_private.academy_certificates select * from jsonb_populate_recordset(null::pintart_private.academy_certificates,archive#>'{records,academy_certificates}');
 insert into pintart_private.email_outbox
 select (jsonb_populate_record(null::pintart_private.email_outbox,x||jsonb_build_object('recipient_hash',repeat('0',64),'request_id',null)
   ||case when x->>'status'='queued' then jsonb_build_object('status','skipped','reason','restore_no_resend','completed_at',now())
          when x->>'status'='sending' then jsonb_build_object('status','unknown','reason','restore_no_resend','completed_at',now())
          else '{}'::jsonb end)).*
 from jsonb_array_elements(archive#>'{records,email_outbox}') x where x->>'kind'='academy_certificate';
 restored:=public.pintart_operational_backup();
 if archive#>'{records,academy_certificates}' is distinct from restored#>'{records,academy_certificates}'
 or (select count(*) from pintart_private.email_outbox where kind='academy_certificate' and status in ('queued','sending'))<>0
 or (select status from pintart_private.email_outbox where event_key=o.event_key)<>'accepted'
 or (select status from pintart_private.email_outbox where event_key=o2.event_key)<>'unknown'
 or public.pintart_academy('','verify',jsonb_build_object('code',code,'student',cert->>'student'))->>'valid'<>'true'
 then raise exception 'certificate safe recovery failed';end if;
 perform set_config('request.jwt.claims',(claims::jsonb||'{"aal":"aal1"}'::jsonb)::text,true);
 begin perform public.pintart_academy('','admin_certificate',jsonb_build_object('course',c,'id',rid));raise exception 'AAL1 certificate admin accepted';exception when insufficient_privilege then null;end;
end $test$;
rollback;
select 'academy_certificate_completion_and_backup_fixture_passed' result;
