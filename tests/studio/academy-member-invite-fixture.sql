-- Isolated empty homologation only. No network; every fixture row rolls back.
begin;
do $test$
declare actor uuid; sess uuid; claims text; p jsonb; z jsonb; c uuid; draft uuid; rid uuid; token_a text; token_b text; code text; o pintart_private.email_outbox%rowtype; msg jsonb; archive jsonb; restored jsonb; grp text;
begin
 if exists(select 1 from pintart_core.clients) or exists(select 1 from cron.job where active) or exists(select 1 from pintart_private.email_transport_state where enabled or provider_configured) then raise exception 'isolated empty lab required';end if;
 select user_id into actor from pintart_private.admins where user_id is not null limit 1;
 select id into sess from auth.sessions where user_id=actor limit 1;
 if sess is null then sess:=gen_random_uuid();insert into auth.sessions(id,user_id,created_at,updated_at,aal) values(sess,actor,now(),now(),'aal2');end if;
 claims:=jsonb_build_object('sub',actor,'role','authenticated','aal','aal2','session_id',sess,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',extract(epoch from now())::bigint)))::text;
 perform set_config('request.jwt.claim.sub',actor::text,true);perform set_config('request.jwt.claims',claims,true);
 z:=public.pintart_admin_state('load','{}');p:=z->'payload';
 p:=p||jsonb_build_object('clients','[{"id":"academy_fixture_a","name":"Aluna fictícia","phone":"+5547990000011","birth":"1990-01-01","email":"academy-a@example.com","cashback":0,"noshow":0,"consent":true,"emailNotifications":true},{"id":"academy_fixture_b","name":"Cliente sem matrícula","phone":"+5547990000012","birth":"1991-01-01","email":"academy-b@example.com","cashback":0,"noshow":0,"consent":false,"emailNotifications":false}]'::jsonb);
 perform public.pintart_admin_state('save',jsonb_build_object('version',(z->>'version')::int,'patch',p,'remove','[]'::jsonb));
 p:='{"title":"Curso fictício","hours":2,"threshold":100,"instructor":"Instrutora fictícia","position":1,"active":true}'::jsonb;
 c:=(public.pintart_academy('','admin_course',p)->>'id')::uuid;
 draft:=(public.pintart_academy('','admin_course',p||'{"title":"Curso rascunho","position":2,"active":false}'::jsonb)->>'id')::uuid;
 token_a:=public.pintart_phone_login('+5547990000011','1990-01-01')->>'token';
 token_b:=public.pintart_phone_login('+5547990000012','1991-01-01')->>'token';
 if token_a is null or token_b is null then raise exception 'fixture login failed';end if;
 if public.pintart_academy(token_a,'student_access',jsonb_build_object('code',pintart_private.academy_student_code('academy_fixture_a'))) is distinct from '{"ok":false}'::jsonb then raise exception 'unenrolled student access granted';end if;
 if public.pintart_academy(token_a,'list','{}')<>'[]'::jsonb or public.pintart_academy(token_b,'list','{}')<>'[]'::jsonb then raise exception 'unenrolled course exposed';end if;
 z:=public.pintart_academy('','admin_enroll',jsonb_build_object('course',c,'client','academy_fixture_a','active',true));rid:=(z->>'id')::uuid;
 if z->>'invite_status'<>'queued' then raise exception 'invite not queued: %',z->>'invite_status';end if;
 z:=public.pintart_academy(token_a,'list','{}');code:=z->0->>'student_code';
 if jsonb_array_length(z)<>1 or code !~ '^PTA-[0-9A-F]{20}$' then raise exception 'eligible course/code missing';end if;
 if public.pintart_academy(token_a,'student_access',jsonb_build_object('code',code)) is distinct from '{"ok":true}'::jsonb
 or public.pintart_academy(token_a,'student_access',jsonb_build_object('code',' '||lower(code)||' ')) is distinct from '{"ok":true}'::jsonb
 or public.pintart_academy(token_b,'student_access',jsonb_build_object('code',code)) is distinct from '{"ok":false}'::jsonb
 or public.pintart_academy(token_a,'student_access',jsonb_build_object('code',repeat('0',24))) is distinct from '{"ok":false}'::jsonb
 or public.pintart_academy(token_a,'student_access','{}') is distinct from '{"ok":false}'::jsonb
 or public.pintart_academy('','student_access',jsonb_build_object('code',code)) is distinct from '{"session_expired":true}'::jsonb
 then raise exception 'student access gate failed';end if;
 if public.pintart_academy(token_b,'list','{}')<>'[]'::jsonb then raise exception 'other client sees course';end if;
 begin perform public.pintart_academy(token_b,'detail',jsonb_build_object('course',c));raise exception 'unauthorized detail accepted';exception when insufficient_privilege then null;end;
 select * into strict o from pintart_private.email_outbox where event_key='academy_invite:'||rid::text;
 msg:=pintart_private.email_payload(o);
 if msg->'to'->0->>'email'<>'academy-a@example.com' or strpos(msg->>'textContent',code)=0 or strpos(msg->>'textContent','https://pintart-seven.vercel.app/cliente?aluna=1')=0 or strpos(msg->>'textContent','1990-01-01')<>0 or strpos(msg->>'textContent','5547990000011')<>0 then raise exception 'invalid invite payload';end if;
 -- Verify the real service RPC prepares the invite; no provider request is made.
 update pintart_private.email_transport_state set enabled=true where id=1;
 update pintart_private.email_outbox set status='sending',attempted_at=now() where id=o.id;
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 z:=public.pintart_email_transport('payload',jsonb_build_object('id',o.id));
 if z->'ok'<>'true'::jsonb or z->'payload' is distinct from msg then raise exception 'worker did not prepare invite';end if;
 perform set_config('request.jwt.claims',claims,true);
 update pintart_private.email_transport_state set enabled=false where id=1;
 update pintart_private.email_outbox set status='queued',attempted_at=null where id=o.id;
 z:=public.pintart_academy('','admin_invite',jsonb_build_object('course',c,'id',rid));
 if z->>'phone'<>'+5547990000011' or z->>'student_code'<>code or z->>'message'<>msg->>'textContent' then raise exception 'WhatsApp invite mismatch';end if;
 perform public.pintart_academy('','admin_enroll',jsonb_build_object('course',c,'client','academy_fixture_a','active',true));
 if (select count(*) from pintart_private.email_outbox where kind='academy_invite')<>1 then raise exception 'duplicate invite';end if;
 -- Consent is checked again on dispatch. Do not send if the address changed.
 update pintart_core.clients set email='academy-updated@example.com' where id='academy_fixture_a';
 if pintart_private.email_payload(o) is not null then raise exception 'stale invite accepted';end if;
 update pintart_core.clients set email='academy-a@example.com' where id='academy_fixture_a';
 -- A draft does not grant access or send an invitation.
 perform public.pintart_academy('','admin_enroll',jsonb_build_object('course',draft,'client','academy_fixture_a','active',true));
 if (select count(*) from pintart_private.email_outbox where kind='academy_invite')<>1 or jsonb_array_length(public.pintart_academy(token_a,'list','{}'))<>1 then raise exception 'draft exposed';end if;
 perform public.pintart_academy('','admin_course',p||jsonb_build_object('id',draft,'title','Curso publicado','position',2));
 z:=public.pintart_academy(token_a,'list','{}');
 if jsonb_array_length(z)<>2 or z->1->>'student_code'<>code or (select count(*) from pintart_private.email_outbox where kind='academy_invite')<>2 then raise exception 'publish or stable code failed';end if;
 -- Revocation hides the course and invalidates queued payloads.
 perform public.pintart_academy('','admin_enroll',jsonb_build_object('course',c,'client','academy_fixture_a','active',false));
 if pintart_private.email_payload(o) is not null or jsonb_array_length(public.pintart_academy(token_a,'list','{}'))<>1 or (select status from pintart_private.email_outbox where id=o.id)<>'skipped' then raise exception 'revocation failed';end if;
 -- Explicit release without consent still grants course access but skips both delivery channels.
 z:=public.pintart_academy('','admin_enroll',jsonb_build_object('course',c,'client','academy_fixture_b','active',true));
 if z->>'invite_status'<>'not_queued' then raise exception 'unconsented invite queued';end if;
 z:=public.pintart_academy('','admin_invite',jsonb_build_object('course',c,'id',z->>'id'));
 if z->>'phone' is not null or z->>'student_code'=code then raise exception 'unconsented WhatsApp or duplicate student code';end if;
 -- Restore the related course, enrollment and notification collections from the operational archive.
 -- No public endpoint can perform this; fixture is restricted to the empty lab and rolls back.
 archive:=public.pintart_operational_backup();
 if jsonb_array_length(archive#>'{records,academy_courses}')<>2 or jsonb_array_length(archive#>'{records,academy_enrollments}')<>3 or jsonb_array_length(archive#>'{records,email_outbox}')<>2 then raise exception 'academy archive incomplete';end if;
 delete from pintart_private.email_outbox where kind='academy_invite';
 delete from pintart_private.academy_enrollments;
 delete from pintart_private.academy_courses;
 insert into pintart_private.academy_courses select * from jsonb_populate_recordset(null::pintart_private.academy_courses,archive#>'{records,academy_courses}');
 insert into pintart_private.academy_enrollments select * from jsonb_populate_recordset(null::pintart_private.academy_enrollments,archive#>'{records,academy_enrollments}');
 -- The operational export intentionally omits the recipient hash and net request ID.
 -- Restore history only: do not recreate actionable email jobs from an archive.
 if exists(select 1 from jsonb_array_elements(archive#>'{records,email_outbox}') x where x ? 'recipient_hash' or x ? 'request_id') then raise exception 'private transport keys exposed';end if;
 insert into pintart_private.email_outbox
 select (jsonb_populate_record(null::pintart_private.email_outbox,x||jsonb_build_object('recipient_hash',repeat('0',64),'request_id',null)
   ||case when x->>'status'='queued' then jsonb_build_object('status','skipped','reason','restore_no_resend','completed_at',now())
          when x->>'status'='sending' then jsonb_build_object('status','unknown','reason','restore_no_resend','completed_at',now())
          else '{}'::jsonb end)).*
 from jsonb_array_elements(archive#>'{records,email_outbox}') x;
 restored:=public.pintart_operational_backup();
 foreach grp in array ARRAY['academy_courses','academy_enrollments'] loop
  if archive->'records'->grp is distinct from restored->'records'->grp then raise exception 'academy recovery mismatch: %',grp;end if;
 end loop;
 if (select count(*) from pintart_private.email_outbox where kind='academy_invite')<>2
 or exists(select 1 from pintart_private.email_outbox where kind='academy_invite' and (status in ('queued','sending') or pintart_private.email_payload(email_outbox) is not null))
 or exists(select 1 from jsonb_array_elements(archive#>'{records,email_outbox}') x
  where not exists(select 1 from pintart_private.email_outbox y where y.id=(x->>'id')::uuid and y.event_key=x->>'event_key' and y.client_id=x->>'client_id' and y.kind=x->>'kind' and y.status=case when x->>'status'='queued' then 'skipped' when x->>'status'='sending' then 'unknown' else x->>'status' end))
 then raise exception 'invite history recovery unsafe';end if;
 if jsonb_array_length(public.pintart_academy(token_a,'list','{}'))<>1 or pintart_private.email_payload(o) is not null then raise exception 'recovered access/revocation differs';end if;
 perform public.pintart_academy('','admin_enroll',jsonb_build_object('course',draft,'client','academy_fixture_a','active',false));
 if public.pintart_academy(token_a,'student_access',jsonb_build_object('code',code)) is distinct from '{"ok":false}'::jsonb then raise exception 'revoked student access granted';end if;
 perform set_config('request.jwt.claims',(claims::jsonb||'{"aal":"aal1"}'::jsonb)::text,true);
 begin perform public.pintart_academy('','admin_invite',jsonb_build_object('course',c,'id',rid));raise exception 'admin without AAL2 accepted';exception when insufficient_privilege then null;end;
end $test$;
rollback;
select 'academy_member_invite_fixture_passed' result;
