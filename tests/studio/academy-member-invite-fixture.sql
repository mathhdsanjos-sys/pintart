-- Isolated empty homologation only. No network; every fixture row rolls back.
begin;
do $test$
declare actor uuid; sess uuid; claims text; p jsonb; z jsonb; c uuid; draft uuid; rid uuid; token_a text; token_b text; code text; o pintart_private.email_outbox%rowtype; msg jsonb;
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
 if public.pintart_academy(token_a,'list','{}')<>'[]'::jsonb or public.pintart_academy(token_b,'list','{}')<>'[]'::jsonb then raise exception 'unenrolled course exposed';end if;
 z:=public.pintart_academy('','admin_enroll',jsonb_build_object('course',c,'client','academy_fixture_a','active',true));rid:=(z->>'id')::uuid;
 if z->>'invite_status'<>'queued' then raise exception 'invite not queued: %',z->>'invite_status';end if;
 z:=public.pintart_academy(token_a,'list','{}');code:=z->0->>'student_code';
 if jsonb_array_length(z)<>1 or code !~ '^PTA-[0-9A-F]{20}$' then raise exception 'eligible course/code missing';end if;
 if public.pintart_academy(token_b,'list','{}')<>'[]'::jsonb then raise exception 'other client sees course';end if;
 begin perform public.pintart_academy(token_b,'detail',jsonb_build_object('course',c));raise exception 'unauthorized detail accepted';exception when insufficient_privilege then null;end;
 select * into strict o from pintart_private.email_outbox where event_key='academy_invite:'||rid::text;
 msg:=pintart_private.email_payload(o);
 if msg->'to'->0->>'email'<>'academy-a@example.com' or strpos(msg->>'textContent',code)=0 or strpos(msg->>'textContent','https://pintart-seven.vercel.app/cliente')=0 or strpos(msg->>'textContent','1990-01-01')<>0 or strpos(msg->>'textContent','5547990000011')<>0 then raise exception 'invalid invite payload';end if;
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
 perform set_config('request.jwt.claims',(claims::jsonb||'{"aal":"aal1"}'::jsonb)::text,true);
 begin perform public.pintart_academy('','admin_invite',jsonb_build_object('course',c,'id',rid));raise exception 'admin without AAL2 accepted';exception when insufficient_privilege then null;end;
end $test$;
rollback;
select 'academy_member_invite_fixture_passed' result;
