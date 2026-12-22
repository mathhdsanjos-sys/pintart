-- Dedicated student entry. Existing telephone session and active enrollment remain mandatory.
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
 if not is_admin and action='student_access' then
  return jsonb_build_object('ok',coalesce(upper(btrim(args->>'code'))=pintart_private.academy_student_code(cid),false)
   and exists(select 1 from pintart_private.academy_enrollments x join pintart_private.academy_courses c on c.id=x.course_id where x.client_id=cid and x.active and c.active));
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
 end $function$
;

CREATE OR REPLACE FUNCTION pintart_private.academy_invite_text(cid text, course_title text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE STRICT
 SET search_path TO ''
AS $function$
 select 'Olá! Seu acesso ao curso '||course_title||' da Pintart Esmalteria foi liberado.'||E'\n\nCódigo de aluna: '||pintart_private.academy_student_code(cid)||E'\n\nComo acessar:\n1. Abra https://pintart-seven.vercel.app/cliente?aluna=1\n2. Informe seu código de aluna, o telefone cadastrado (inclua +55 e DDD) e sua data de nascimento.\n3. Abra seu curso na Área da aluna.\n\nO código identifica sua matrícula; não é uma senha. Não compartilhe sua data de nascimento. Em caso de dúvida, fale com Raquel.\nPintart Esmalteria'
$function$
;

