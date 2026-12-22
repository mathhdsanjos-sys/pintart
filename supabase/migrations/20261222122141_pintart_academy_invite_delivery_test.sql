-- Isolated, explicitly initiated invitation test; no customer or enrollment inserted.
alter table pintart_private.email_test_outbox drop constraint email_test_outbox_kind_check;
alter table pintart_private.email_test_outbox add constraint email_test_outbox_kind_check check(kind in ('test','daily_summary','receipt','accounting_package','academy_invite_test'));
alter table pintart_private.email_test_outbox drop constraint email_admin_kind_report;
alter table pintart_private.email_test_outbox add constraint email_admin_kind_report check(
 ((kind in ('test','academy_invite_test')) and report_id is null and receipt_id is null and accounting_event_id is null and accounting_snapshot_hash is null)
 or (kind='daily_summary' and report_id is not null and receipt_id is null and accounting_event_id is null and accounting_snapshot_hash is null)
 or (kind='receipt' and report_id is null and receipt_id is not null and accounting_event_id is null and accounting_snapshot_hash is null)
 or (kind='accounting_package' and report_id is null and receipt_id is null and accounting_event_id is not null and accounting_snapshot_hash is not null and status<>'queued'));
alter table pintart_private.email_test_outbox add constraint academy_invite_test_official_recipient check(kind<>'academy_invite_test' or (recipient='pintartesmalteriaa@gmail.com' and not attachment_test));

create or replace function pintart_private.academy_invite_wakeup() returns void
language plpgsql set search_path='' as $$
begin
 -- At most once in a transaction, including when publishing several enrollments.
 if current_setting('pintart.academy_dispatch_requested',true)='yes' then return;end if;
 if not exists(select 1 from pintart_private.email_transport_state where id=1 and enabled and provider_configured) then return;end if;
 begin
  perform pintart_private.email_transport_tick();
  perform set_config('pintart.academy_dispatch_requested','yes',true);
 exception when others then
  -- The durable queue will be processed by the existing cron as a fallback.
  raise warning 'Pintart invitation dispatch request failed (SQLSTATE %)',SQLSTATE;
 end;
end $$;

create or replace function pintart_private.academy_invite_test_message() returns text
language sql immutable set search_path='' as $$
 select E'TESTE FICTÍCIO — demonstração solicitada pela administração. Nenhuma matrícula foi criada, nenhum dado de cliente foi usado. Não é necessário entrar no portal.\n\n'||pintart_private.academy_invite_text('pintart-demonstracao-convite-v1','Demonstração (sem matrícula)')
$$;

create or replace function pintart_private.academy_invite_test(send_mail boolean) returns jsonb
language plpgsql set search_path='' as $$
declare o pintart_private.email_test_outbox%rowtype; ready boolean; remaining int; eligible boolean;
begin
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501';end if;
 if send_mail then perform pg_advisory_xact_lock(hashtextextended('pintart_academy_invite_test',0)); end if;
 select enabled and provider_configured into ready from pintart_private.email_transport_state where id=1;
 select greatest(0,240-(select count(*) from pintart_private.email_outbox where attempted_at>=now()-interval '24 hours')-(select count(*) from pintart_private.email_test_outbox where attempted_at>=now()-interval '24 hours'))::int into remaining;
 select * into o from pintart_private.email_test_outbox where kind='academy_invite_test' order by created_at desc,id desc limit 1;
 eligible:=coalesce(ready,false) and remaining>0 and (o.id is null or (o.created_at<=now()-interval '24 hours' and o.status not in ('sending','queued')));
 if send_mail and eligible then
  insert into pintart_private.email_test_outbox(kind,recipient,requested_by,expires_at)
  values('academy_invite_test','pintartesmalteriaa@gmail.com',auth.uid(),now()+interval '2 hours') returning * into o;
  eligible:=false;
  perform pintart_private.academy_invite_wakeup();
 end if;
 return jsonb_build_object('recipient','pintartesmalteriaa@gmail.com','message',pintart_private.academy_invite_test_message(),'ready',coalesce(ready,false),'can_send',eligible,'remaining',remaining,
  'last',case when o.id is not null then jsonb_build_object('status',o.status,'created_at',o.created_at,'completed_at',o.completed_at,'http_status',o.http_status) else null end);
end $$;

revoke all on function pintart_private.academy_invite_wakeup(),pintart_private.academy_invite_test_message(),pintart_private.academy_invite_test(boolean) from public,anon,authenticated,service_role;

create or replace function pintart_private.queue_academy_invite(eid uuid) returns void
language plpgsql set search_path='' as $$
declare e pintart_private.academy_enrollments%rowtype; recipient text; queued_count bigint;
begin
 select x.* into e from pintart_private.academy_enrollments x join pintart_private.academy_courses c on c.id=x.course_id where x.id=eid and x.active and c.active;
 if not found or not pintart_private.email_eligible(e.client_id,false) or not pintart_private.phone_identity_enabled(e.client_id) then return; end if;
 select c.email into recipient from pintart_core.clients c where c.id=e.client_id;
 insert into pintart_private.email_outbox(event_key,kind,client_id,recipient_hash,scheduled_at,expires_at)
 values('academy_invite:'||eid::text,'academy_invite',e.client_id,encode(sha256(convert_to(recipient,'UTF8')),'hex'),now(),now()+interval '7 days')
 on conflict(event_key) do update set status='queued',recipient_hash=excluded.recipient_hash,scheduled_at=excluded.scheduled_at,expires_at=excluded.expires_at,completed_at=null,reason=null
 where email_outbox.status='skipped' and email_outbox.attempted_at is null;
 get diagnostics queued_count=ROW_COUNT;
 if queued_count>0 then perform pintart_private.academy_invite_wakeup();end if;
end $$;

CREATE OR REPLACE FUNCTION pintart_private.academy(token text, action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
 declare s pintart_private.phone_portal_session%rowtype; cid text; cr pintart_private.academy_courses%rowtype;
 en pintart_private.academy_enrollments%rowtype; md pintart_private.academy_modules%rowtype; ls pintart_private.academy_lessons%rowtype;
 mat pintart_private.academy_materials%rowtype; cm pintart_private.academy_comments%rowtype; cert jsonb; raw bytea;
 course_id uuid; module_id uuid; lesson_id uuid; rid uuid; is_admin boolean:=false; activeval boolean; invite_phone text; invite_name text;
 begin
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>1400000 then raise exception 'Dados inválidos.' using errcode='22023';end if;
 if action='verify' then
  if coalesce(args->>'code','')!~*'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' or length(coalesce(args->>'student','')) not between 1 and 200 then return jsonb_build_object('valid',false);end if;
  return coalesce((select jsonb_build_object('valid',true,'course',x.course,'hours',x.hours,'issued_on',x.issued_on)
    from pintart_private.academy_certificates x where x.code=(args->>'code')::uuid and lower(trim(x.student))=lower(trim(args->>'student'))),jsonb_build_object('valid',false));
 end if;
 if left(coalesce(action,''),6)='admin_' then
  if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
  is_admin:=true;
 else
  if coalesce(token,'')!~'^[a-f0-9]{64}$' then return jsonb_build_object('session_expired',true);end if;
  select * into s from pintart_private.phone_portal_session x where x.token_hash=sha256(convert_to(token,'UTF8')) for update;
  if not found or s.expires_at<=now() or s.last_used<=now()-interval '30 minutes' or not pintart_private.phone_portal_link_ok(s.client_id,s.user_id,s.revision,s.identity_hash) then return jsonb_build_object('session_expired',true);end if;
  cid:=s.client_id;
  update pintart_private.phone_portal_session x set last_used=now() where x.token_hash=s.token_hash;
 end if;
 if is_admin and action in ('admin_invite_test','admin_invite_test_status') then
  return pintart_private.academy_invite_test(action='admin_invite_test');
 end if;
 if action='admin_list' then
  return coalesce((select jsonb_agg(to_jsonb(c)||jsonb_build_object('students',(select count(*) from pintart_private.academy_enrollments x where x.course_id=c.id and x.active)) order by c.position,c.title) from pintart_private.academy_courses c),'[]'::jsonb);
 elsif action='list' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'title',c.title,'description',c.description,'hours',c.hours,'student_code',pintart_private.academy_student_code(x.client_id),'progress',pintart_private.academy_progress_summary(x.id,c.id)) order by c.position,c.title) from pintart_private.academy_enrollments x join pintart_private.academy_courses c on c.id=x.course_id where x.client_id=cid and x.active and c.active),'[]'::jsonb);
 end if;
 course_id:=nullif(args->>'course','')::uuid; module_id:=nullif(args->>'module','')::uuid; lesson_id:=nullif(args->>'lesson','')::uuid;rid:=nullif(args->>'id','')::uuid;
 if is_admin and action='admin_course' then
  if rid is null then
   insert into pintart_private.academy_courses(title,description,hours,threshold,instructor,certificate_text,support_url,position,active)
   values(trim(args->>'title'),coalesce(args->>'description',''),(args->>'hours')::numeric,(args->>'threshold')::integer,trim(args->>'instructor'),coalesce(args->>'certificate_text',''),coalesce(args->>'support_url',''),(args->>'position')::int,coalesce((args->>'active')::boolean,false)) returning * into cr;
  else
   select x.active into activeval from pintart_private.academy_courses x where x.id=rid for update;
   update pintart_private.academy_courses x set title=trim(args->>'title'),description=coalesce(args->>'description',''),hours=(args->>'hours')::numeric,threshold=(args->>'threshold')::int,instructor=trim(args->>'instructor'),certificate_text=coalesce(args->>'certificate_text',''),support_url=coalesce(args->>'support_url',''),position=(args->>'position')::int,active=coalesce((args->>'active')::boolean,false) where x.id=rid returning * into cr;
   if not found then raise exception 'Curso indisponível.' using errcode='22023';end if;
  end if;
  if cr.active and activeval is false then
    perform pintart_private.queue_academy_invite(x.id) from pintart_private.academy_enrollments x where x.course_id=cr.id and x.active;
  end if;
  return jsonb_build_object('id',cr.id);
 end if;
 select * into cr from pintart_private.academy_courses x where x.id=course_id for update;
 if not found then raise exception 'Curso indisponível.' using errcode='42501';end if;
 if not is_admin then
  select * into en from pintart_private.academy_enrollments x where x.course_id=cr.id and x.client_id=cid and x.active for update;
  if not found or not cr.active then raise exception 'Curso indisponível.' using errcode='42501';end if;
 end if;
 if action='admin_detail' or action='detail' then
  if not is_admin then cert:=pintart_private.academy_issue(en.id);end if;
  return to_jsonb(cr)||jsonb_build_object('modules',coalesce((select jsonb_agg(to_jsonb(m)||jsonb_build_object('lessons',coalesce((select jsonb_agg((to_jsonb(l)-'video'-'description')||case when is_admin then jsonb_build_object('video',l.video,'description',l.description) else '{}'::jsonb end||jsonb_build_object('completed',exists(select 1 from pintart_private.academy_progress p where p.enrollment_id=en.id and p.lesson_id=l.id)) order by l.position,l.title) from pintart_private.academy_lessons l where l.module_id=m.id and (is_admin or l.active)),'[]'::jsonb)) order by m.position,m.title) from pintart_private.academy_modules m where m.course_id=cr.id and (is_admin or m.active)),'[]'::jsonb))
  ||case when is_admin then jsonb_build_object('enrollments',coalesce((select jsonb_agg(to_jsonb(x)||jsonb_build_object('name',c.name,'student_code',pintart_private.academy_student_code(x.client_id),'invite_status',pintart_private.academy_invite_status(x.id),'progress',pintart_private.academy_progress_summary(x.id,cr.id),'certificate',exists(select 1 from pintart_private.academy_certificates f where f.enrollment_id=x.id)) order by c.name) from pintart_private.academy_enrollments x join pintart_core.clients c on c.id=x.client_id where x.course_id=cr.id),'[]'::jsonb))
  else jsonb_build_object('progress',pintart_private.academy_progress_summary(en.id,cr.id),'last_lesson',en.last_lesson,'certificate',cert) end;
 elsif is_admin and action in ('admin_invite','admin_invite_email') then
  select * into en from pintart_private.academy_enrollments x where x.id=rid and x.course_id=cr.id and x.active;
  if not found or not cr.active then raise exception 'Acesso não liberado para esta aluna.' using errcode='42501';end if;
  if action='admin_invite_email' then
    perform pintart_private.queue_academy_invite(en.id);
  end if;
  select c.name,case when c.consent and pintart_private.phone_identity_enabled(c.id) and c.phone~'^\+55[1-9][0-9][0-9]{8,9}$' then c.phone else null end into invite_name,invite_phone from pintart_core.clients c where c.id=en.client_id;
  return jsonb_build_object('name',invite_name,'phone',invite_phone,'student_code',pintart_private.academy_student_code(en.client_id),'invite_status',pintart_private.academy_invite_status(en.id),'message',pintart_private.academy_invite_text(en.client_id,cr.title));
 elsif action='admin_enroll' then
  if nullif(args->>'client','') is null then raise exception 'Selecione a aluna.' using errcode='22023';end if;
  insert into pintart_private.academy_enrollments(course_id,client_id,active) values(cr.id,args->>'client',coalesce((args->>'active')::boolean,false))
  on conflict on constraint academy_enrollments_course_id_client_id_key do update set active=excluded.active,updated_at=now() returning * into en;
  if en.active then
    perform pintart_private.queue_academy_invite(en.id);
  else
    update pintart_private.email_outbox set status='skipped',reason='access_revoked',completed_at=now() where event_key='academy_invite:'||en.id::text and status='queued';
  end if;
  return jsonb_build_object('ok',true,'id',en.id,'invite_status',pintart_private.academy_invite_status(en.id));
 elsif action='admin_module' then
  if rid is null then insert into pintart_private.academy_modules(course_id,title,position,active) values(cr.id,trim(args->>'title'),(args->>'position')::int,coalesce((args->>'active')::boolean,false)) returning * into md;
  else update pintart_private.academy_modules x set title=trim(args->>'title'),position=(args->>'position')::int,active=coalesce((args->>'active')::boolean,false) where x.id=rid and x.course_id=cr.id returning * into md;if not found then raise exception 'Módulo indisponível.' using errcode='22023';end if; end if;
  return jsonb_build_object('id',md.id);
 elsif action='admin_lesson' then
  select * into md from pintart_private.academy_modules x where x.id=module_id and x.course_id=cr.id;
  if not found then raise exception 'Módulo indisponível.' using errcode='22023';end if;
  if rid is null then insert into pintart_private.academy_lessons(module_id,title,description,video,position,required,active) values(md.id,trim(args->>'title'),coalesce(args->>'description',''),coalesce(args->>'video',''),(args->>'position')::int,coalesce((args->>'required')::boolean,true),coalesce((args->>'active')::boolean,false)) returning * into ls;
  else update pintart_private.academy_lessons x set title=trim(args->>'title'),description=coalesce(args->>'description',''),video=coalesce(args->>'video',''),position=(args->>'position')::int,required=coalesce((args->>'required')::boolean,true),active=coalesce((args->>'active')::boolean,false) where x.id=rid and x.module_id=md.id returning * into ls;if not found then raise exception 'Aula indisponível.' using errcode='22023';end if; end if;
  return jsonb_build_object('id',ls.id);
 end if;
 select l.* into ls from pintart_private.academy_lessons l join pintart_private.academy_modules m on m.id=l.module_id where l.id=lesson_id and m.course_id=cr.id and (is_admin or (l.active and m.active));
 if not found then raise exception 'Aula indisponível.' using errcode='42501';end if;
 if action='lesson' or action='admin_lesson_detail' then
  if not is_admin then update pintart_private.academy_enrollments x set last_lesson=ls.id,updated_at=now() where x.id=en.id;end if;
  return to_jsonb(ls)||jsonb_build_object('completed',exists(select 1 from pintart_private.academy_progress p where p.enrollment_id=en.id and p.lesson_id=ls.id),
   'materials',coalesce((select jsonb_agg(to_jsonb(x)-'pdf'||jsonb_build_object('size',octet_length(x.pdf)) order by x.created_at) from pintart_private.academy_materials x where x.lesson_id=ls.id and (is_admin or x.active)),'[]'::jsonb),
   'comments',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'body',x.body,'reply',x.reply,'status',x.status,'created_at',x.created_at,'author',case when is_admin then c.name else split_part(c.name,' ',1) end,'mine',x.enrollment_id=en.id) order by x.created_at) from pintart_private.academy_comments x join pintart_private.academy_enrollments a on a.id=x.enrollment_id join pintart_core.clients c on c.id=a.client_id where x.lesson_id=ls.id and (is_admin or (x.status='published' and a.active) or x.enrollment_id=en.id)),'[]'::jsonb));
 elsif action='complete' then
  insert into pintart_private.academy_progress(enrollment_id,lesson_id) values(en.id,ls.id) on conflict on constraint academy_progress_enrollment_id_lesson_id_key do nothing;
  update pintart_private.academy_enrollments x set last_lesson=ls.id,updated_at=now() where x.id=en.id;
  return jsonb_build_object('progress',pintart_private.academy_progress_summary(en.id,cr.id),'certificate',pintart_private.academy_issue(en.id));
 elsif action='comment' then
  if (select count(*) from pintart_private.academy_comments x where x.enrollment_id=en.id and x.created_at>now()-interval '1 day')>=20 then raise exception 'Limite diário de comentários atingido.' using errcode='22023';end if;
  insert into pintart_private.academy_comments(lesson_id,enrollment_id,body) values(ls.id,en.id,trim(args->>'body'));
  return jsonb_build_object('ok',true);
 elsif action='admin_comment' then
  update pintart_private.academy_comments x set status=args->>'status',reply=coalesce(args->>'reply','') where x.id=rid and x.lesson_id=ls.id returning * into cm;
  if not found then raise exception 'Comentário indisponível.' using errcode='22023';end if;
  return jsonb_build_object('ok',true);
 elsif action='admin_material' then
  if rid is not null then
   update pintart_private.academy_materials x set active=coalesce((args->>'active')::boolean,false) where x.id=rid and x.lesson_id=ls.id returning * into mat;
   if not found then raise exception 'Material indisponível.' using errcode='22023';end if;
  else
   raw:=decode(args->>'pdf','base64');
   perform pg_advisory_xact_lock(71992026);
   if (select coalesce(sum(octet_length(x.pdf)),0) from pintart_private.academy_materials x)+octet_length(raw)>10000000 then raise exception 'Limite gratuito de apostilas atingido (10 MB).' using errcode='22023';end if;
   insert into pintart_private.academy_materials(lesson_id,title,pdf) values(ls.id,trim(args->>'title'),raw) returning * into mat;
  end if;
  return jsonb_build_object('id',mat.id);
 elsif action in ('download','admin_download') then
  select * into mat from pintart_private.academy_materials x where x.id=rid and x.lesson_id=ls.id and (is_admin or x.active);
  if not found then raise exception 'Material indisponível.' using errcode='42501';end if;
  return jsonb_build_object('title',mat.title,'pdf',replace(encode(mat.pdf,'base64'),E'\n',''));
 end if;
 raise exception 'Ação inválida.' using errcode='22023';
 end $function$;

CREATE OR REPLACE FUNCTION pintart_private.email_transport_service(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare configured boolean; enabled_now boolean; remaining integer; claimed jsonb; rid uuid; o pintart_private.email_outbox%rowtype; body jsonb; outcome text; status_code integer; testrow pintart_private.email_test_outbox%rowtype; test_ids jsonb; daily_prepared boolean:=false; report_row pintart_private.relationship_daily_reports%rowtype; report_text text; daily_snapshot jsonb;
begin
 -- Grant this RPC to the Edge runtime service role only, never browser roles.
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'Worker only.' using errcode='42501';end if;
 if action='claim' then
   if coalesce(args->>'challenge','')!~'^[a-f0-9]{64}$' or jsonb_typeof(args->'configured') is distinct from 'boolean' then return jsonb_build_object('authorized',false);end if;
   configured:=(args->>'configured')::boolean;
   update pintart_private.email_transport_state set consumed_at=now(),last_checked_at=now(),provider_configured=configured,last_result=case when configured then 'ready' else 'missing_secret' end
   where id=1 and token_hash=sha256(convert_to(args->>'challenge','UTF8')) and expires_at>now() and consumed_at is null
   returning enabled into enabled_now;
   if not found then return jsonb_build_object('authorized',false);end if;
   -- No retries after an ambiguous provider interaction; a committed claim
   -- consumes the event before network I/O, including if the worker crashes.
   update pintart_private.email_outbox set status='unknown',completed_at=now(),reason='worker_interrupted' where status='sending' and attempted_at<now()-interval '15 minutes';
   update pintart_private.email_outbox set status='skipped',completed_at=now(),reason='expired' where status='queued' and expires_at<=now();
   update pintart_private.email_test_outbox set status='unknown',completed_at=now() where status='sending' and attempted_at<now()-interval '15 minutes';
   update pintart_private.email_test_outbox set status='skipped',completed_at=now() where status='queued' and expires_at<=now();
   if not configured then return jsonb_build_object('authorized',true,'ids','[]'::jsonb);end if;
   -- Evaluate and prepare eligible reports in the same dispatch cycle.
   if enabled_now then
     -- A malformed daily snapshot must not stop confirmations, reminders, or receipts.
     -- The independent scheduled daily job still surfaces its own errors in cron.
     begin
       perform pintart_private.relationship_daily_tick();
       daily_prepared:=true;
     exception when others then
       raise warning 'Pintart daily report preparation failed (SQLSTATE %)', SQLSTATE;
     end;
   end if;
   select greatest(0,240-(select count(*) from pintart_private.email_outbox where attempted_at>=now()-interval '24 hours')-(select count(*) from pintart_private.email_test_outbox where attempted_at>=now()-interval '24 hours'))::integer into remaining;
   with picked as (select id from pintart_private.email_test_outbox where status='queued' and ((kind='test' and (not attachment_test or (attachment_test_round=3 and args->'attachment_combined'='true'::jsonb))) or (kind='academy_invite_test' and enabled_now and recipient='pintartesmalteriaa@gmail.com') or (kind='daily_summary' and enabled_now and daily_prepared and recipient='pintartesmalteriaa@gmail.com'
     and args->'daily_pdf'='true'::jsonb
     and exists(select 1 from pintart_private.relationship_daily_config cfg where cfg.id=1 and cfg.enabled and cfg.email_enabled and cfg.email_recipient='pintartesmalteriaa@gmail.com')
     and exists(select 1 from pintart_private.relationship_daily_pdf pdf join pintart_private.relationship_daily_reports dr on dr.id=pdf.report_id
      where pdf.report_id=email_test_outbox.report_id and pintart_private.daily_report_ready(dr.report_date))) or (kind='receipt' and enabled_now and args->'receipt_pdf'='true'::jsonb)) order by case when kind in ('test','academy_invite_test') then 0 else 1 end,created_at limit least(remaining,3) for update skip locked),
   claimed_tests as (update pintart_private.email_test_outbox x set status='sending',attempted_at=now() from picked where x.id=picked.id returning x.id)
   select coalesce(jsonb_agg(id),'[]'::jsonb) into test_ids from claimed_tests;
   if not enabled_now then return jsonb_build_object('authorized',true,'ids',test_ids);end if;
   if exists(select 1 from pintart_core.document_properties where section='settings' and property='emailAutomation' and value='false'::jsonb) then return jsonb_build_object('authorized',true,'ids',test_ids);end if;
   perform 1 from pintart_private.state_head where id=1 for share;
   perform pintart_private.enqueue_timed_emails();
   remaining:=greatest(0,remaining-jsonb_array_length(test_ids));
   with picked as (select id from pintart_private.email_outbox where status='queued' and scheduled_at<=now() order by case when kind in ('confirmation','cancellation','reschedule') then 0 else 1 end,scheduled_at,created_at limit least(remaining,10-jsonb_array_length(test_ids)) for update skip locked),
   claimed_rows as (update pintart_private.email_outbox x set status='sending',attempted_at=now() from picked where x.id=picked.id returning x.id)
   select coalesce(jsonb_agg(id),'[]'::jsonb) into claimed from claimed_rows;
   return jsonb_build_object('authorized',true,'ids',test_ids||claimed);
 end if;
 rid:=(args->>'id')::uuid;
 select * into testrow from pintart_private.email_test_outbox where id=rid and status='sending' for update;
 if found then
   if action='payload' then
     if testrow.expires_at<=now() then update pintart_private.email_test_outbox set status='skipped',completed_at=now() where id=rid;return jsonb_build_object('ok',false);end if;
     if testrow.attachment_test then
       if testrow.recipient<>'pintartesmalteriaa@gmail.com' or testrow.attachment_test_round<>3 then return jsonb_build_object('ok',false);end if;
       return jsonb_build_object('ok',true,'attachment_test',true,'attachment_test_round',3,'payload',jsonb_build_object(
         'sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
         'to',jsonb_build_array(jsonb_build_object('email',testrow.recipient)),
         'subject','Pintart | TESTE FICTÍCIO PDF único',
         'textContent','Teste autorizado pela administração: um PDF único fictício, sem dados reais ou valor fiscal e financeiro.',
         'tags',jsonb_build_array('pintart-attachment-test'),'headers',jsonb_build_object('idempotencyKey',rid::text)));
     end if;
     if testrow.kind='accounting_package' then return jsonb_build_object('ok',false);end if;
     if testrow.kind='academy_invite_test' then
       if testrow.recipient<>'pintartesmalteriaa@gmail.com' or not exists(select 1 from pintart_private.email_transport_state where id=1 and enabled) then
         update pintart_private.email_test_outbox set status='skipped',completed_at=now() where id=rid;return jsonb_build_object('ok',false);
       end if;
       return jsonb_build_object('ok',true,'payload',jsonb_build_object(
         'sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
         'replyTo',jsonb_build_object('email','pintartesmalteriaa@gmail.com'),
         'to',jsonb_build_array(jsonb_build_object('email',testrow.recipient)),
         'subject','Pintart | TESTE FICTÍCIO de convite de aluna',
         'textContent',pintart_private.academy_invite_test_message(),
         'tags',jsonb_build_array('pintart-notificacao','academy_invite_test'),
         'headers',jsonb_build_object('idempotencyKey',rid::text)));
     end if;
     if testrow.kind='receipt' then
       return pintart_private.receipt_email_payload(testrow);
     end if;
     if testrow.kind='daily_summary' then
       if testrow.recipient<>'pintartesmalteriaa@gmail.com' or not exists(select 1 from pintart_private.relationship_daily_config cfg join pintart_private.email_transport_state st on st.id=1 where cfg.id=1 and cfg.enabled and cfg.email_enabled and cfg.email_recipient=testrow.recipient and st.enabled) or exists(select 1 from pintart_core.document_properties where section='settings' and property='emailAutomation' and value='false'::jsonb) then
         update pintart_private.email_test_outbox set status='skipped',completed_at=now() where id=rid;return jsonb_build_object('ok',false);
       end if;
       select * into strict report_row from pintart_private.relationship_daily_reports where id=testrow.report_id;
       perform 1 from pintart_private.state_head where id=1 for share;
       -- An appointment added or changed between claim and payload cannot cause
       -- an early or stale email. No provider call has occurred, so safely requeue.
       if not pintart_private.daily_report_ready(report_row.report_date)
        or (select version from pintart_private.state_head where id=1) is distinct from report_row.source_version then
         update pintart_private.email_test_outbox set status='queued',attempted_at=null where id=rid;
         return jsonb_build_object('ok',false);
       end if;
       report_text:='Pintart Esmalteria — Resumo gerencial de '||to_char(report_row.report_date,'DD/MM/YYYY')||E'\n\nAtendimentos concluídos: '||coalesce(report_row.summary->>'completed','0')||E'\nFaltas: '||coalesce(report_row.summary->>'no_show','0')||E'\nCancelamentos: '||coalesce(report_row.summary->>'cancellations','0')||E'\nServiços brutos: R$ '||replace(to_char((report_row.summary->>'gross')::numeric,'FM999999990.00'),'.',',')||E'\nDescontos: R$ '||replace(to_char((report_row.summary->>'discount')::numeric,'FM999999990.00'),'.',',')||E'\nServiços líquidos: R$ '||replace(to_char((report_row.summary->>'net_services')::numeric,'FM999999990.00'),'.',',')||E'\nRecebido em caixa: R$ '||replace(to_char((report_row.summary->>'received')::numeric,'FM999999990.00'),'.',',')||E'\nCursos (incluídos no caixa): R$ '||replace(to_char((report_row.summary->>'course_received')::numeric,'FM999999990.00'),'.',',')||E'\nSaídas pagas: R$ '||replace(to_char((report_row.summary->>'paid')::numeric,'FM999999990.00'),'.',',')||E'\nSaldo: R$ '||replace(to_char((report_row.summary->>'balance')::numeric,'FM999999990.00'),'.',',');
       report_text:=report_text||E'\n\nPor forma de pagamento:\n'||coalesce((select string_agg(m->>'method'||': recebido R$ '||replace(to_char((m->>'received')::numeric,'FM999999990.00'),'.',',')||' / pago R$ '||replace(to_char((m->>'paid')::numeric,'FM999999990.00'),'.',','),E'\n') from jsonb_array_elements(report_row.summary->'methods') m),'Nenhuma movimentação')||E'\n\nRelatório gerencial gerado após o encerramento dos atendimentos do dia. Consulte o painel para ajustes posteriores. Não é fechamento fiscal.';
       -- The snapshot was frozen in the same transaction as the report.
       select pdf.snapshot into daily_snapshot from pintart_private.relationship_daily_pdf pdf where pdf.report_id=testrow.report_id;
       if found and testrow.recipient='pintartesmalteriaa@gmail.com' then
         return jsonb_build_object('ok',true,'daily_pdf',daily_snapshot,'payload',jsonb_build_object(
           'sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
           'to',jsonb_build_array(jsonb_build_object('email',testrow.recipient)),
           'subject','Pintart | Resumo diário '||to_char(report_row.report_date,'DD/MM/YYYY'),
           'textContent',report_text||E'\n\nSegue um único PDF confidencial com atendimentos em ordem de horário e relação de recibos do dia.',
           'tags',jsonb_build_array('pintart-resumo-diario','pintart-resumo-diario-pdf'),
           'headers',jsonb_build_object('idempotencyKey',rid::text)));
       end if;
       update pintart_private.email_test_outbox set status='skipped',completed_at=now() where id=rid;return jsonb_build_object('ok',false);
     end if;
     return jsonb_build_object('ok',true,'payload',jsonb_build_object('sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),'replyTo',jsonb_build_object('email','pintartesmalteriaa@gmail.com'),'to',jsonb_build_array(jsonb_build_object('email',testrow.recipient)),'subject','Pintart | Teste de notificações','textContent','Esta é uma mensagem de teste solicitada pela administração da Pintart. Nenhum dado de cliente foi incluído.','htmlContent','<html lang="pt-BR"><body style="background:#faf6f0;color:#172a3e;font-family:Arial,sans-serif;padding:28px"><h1 style="font-family:Georgia,serif">Pintart Esmalteria</h1><h2>Teste de notificações</h2><p>Esta é uma mensagem de teste solicitada pela administração da Pintart. Nenhum dado de cliente foi incluído.</p></body></html>','tags',jsonb_build_array('pintart-test'),'headers',jsonb_build_object('idempotencyKey',rid::text)));
   elsif action='finish' then
     outcome:=args->>'outcome';status_code:=(args->>'status_code')::integer;
     if coalesce(outcome,'') not in ('accepted','failed','unknown') or (outcome='accepted' and coalesce(status_code,0) not between 200 and 299) or (outcome='failed' and coalesce(status_code,0) not between 400 and 499) then raise exception 'Invalid provider result.' using errcode='22023';end if;
     update pintart_private.email_test_outbox set status=outcome,completed_at=now(),http_status=status_code where id=rid;
     return jsonb_build_object('ok',true);
   end if;
   raise exception 'Invalid test operation.' using errcode='22023';
 end if;
 select * into o from pintart_private.email_outbox where id=rid and status='sending' and request_id is null for update;
 if not found then return jsonb_build_object('ok',false);end if;
 if action='payload' then
   perform 1 from pintart_private.state_head where id=1 for share;
   select enabled into enabled_now from pintart_private.email_transport_state where id=1;
   if enabled_now and not exists(select 1 from pintart_core.document_properties where section='settings' and property='emailAutomation' and value='false'::jsonb) and (o.kind not like 'reminder_%' or pintart_private.relationship_rule('r1')) and (o.kind not like 'maintenance_%' or pintart_private.relationship_rule('r2')) then body:=pintart_private.email_payload(o);end if;
   if body is null then update pintart_private.email_outbox set status='skipped',completed_at=now(),reason='not_eligible_or_stale' where id=rid;return jsonb_build_object('ok',false);end if;
   return jsonb_build_object('ok',true,'payload',body);
 elsif action='finish' then
   outcome:=args->>'outcome';status_code:=(args->>'status_code')::integer;
   if coalesce(outcome,'') not in ('accepted','failed','unknown') or (outcome='accepted' and coalesce(status_code,0) not between 200 and 299) or (outcome='failed' and coalesce(status_code,0) not between 400 and 499) then raise exception 'Invalid provider result.' using errcode='22023';end if;
   update pintart_private.email_outbox set status=outcome,completed_at=now(),http_status=status_code,reason=case when outcome='accepted' then null when outcome='failed' then 'provider_rejected' else 'ambiguous_response' end where id=rid;
   return jsonb_build_object('ok',true);
 end if;
 raise exception 'Invalid worker operation.' using errcode='22023';
end $function$;

