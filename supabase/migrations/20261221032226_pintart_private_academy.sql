-- Restricted members area. Existing public editorial course catalogue remains independent.
create table pintart_private.academy_courses (
 id uuid primary key default gen_random_uuid(),
 title text not null check(length(trim(title)) between 1 and 150),
 description text not null default '' check(length(description)<=4000),
 hours numeric(6,2) not null check(hours>0 and hours<=1000),
 threshold smallint not null default 100 check(threshold between 1 and 100),
 instructor text not null check(length(trim(instructor)) between 1 and 150),
 certificate_text text not null default '' check(length(certificate_text)<=300),
 support_url text not null default '' check(support_url='' or (length(support_url)<=500 and support_url ~ '^https://(chat[.]whatsapp[.]com|t[.]me)/[A-Za-z0-9_+/-]+$')),
 position integer not null default 1 check(position between 1 and 999),
 active boolean not null default false,
 created_at timestamptz not null default now()
);
create table pintart_private.academy_modules (
 id uuid primary key default gen_random_uuid(),
 course_id uuid not null references pintart_private.academy_courses(id) on delete restrict,
 title text not null check(length(trim(title)) between 1 and 150),
 position integer not null default 1 check(position between 1 and 999),
 active boolean not null default true
);
create table pintart_private.academy_lessons (
 id uuid primary key default gen_random_uuid(),
 module_id uuid not null references pintart_private.academy_modules(id) on delete restrict,
 title text not null check(length(trim(title)) between 1 and 150),
 description text not null default '' check(length(description)<=4000),
 video text not null default '' check(video='' or video ~ '^https://(www[.]youtube-nocookie[.]com/embed/[A-Za-z0-9_-]{11}|player[.]vimeo[.]com/video/[0-9]{1,15}([?]h=[A-Za-z0-9]{1,64})?)$'),
 position integer not null default 1 check(position between 1 and 999),
 required boolean not null default true,
 active boolean not null default true
);
create table pintart_private.academy_enrollments (
 id uuid primary key default gen_random_uuid(),
 course_id uuid not null references pintart_private.academy_courses(id) on delete restrict,
 client_id text not null references pintart_core.clients(id) on delete restrict,
 active boolean not null default true,
 last_lesson uuid references pintart_private.academy_lessons(id) on delete restrict,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(course_id,client_id)
);
create table pintart_private.academy_progress (
 id uuid primary key default gen_random_uuid(),
 enrollment_id uuid not null references pintart_private.academy_enrollments(id) on delete restrict,
 lesson_id uuid not null references pintart_private.academy_lessons(id) on delete restrict,
 completed_at timestamptz not null default now(),
 unique(enrollment_id,lesson_id)
);
create table pintart_private.academy_comments (
 id uuid primary key default gen_random_uuid(),
 lesson_id uuid not null references pintart_private.academy_lessons(id) on delete restrict,
 enrollment_id uuid not null references pintart_private.academy_enrollments(id) on delete restrict,
 body text not null check(length(trim(body)) between 1 and 1500),
 reply text not null default '' check(length(reply)<=1500),
 status text not null default 'pending' check(status in ('pending','published','hidden')),
 created_at timestamptz not null default now()
);
-- PDF bytes stay in the private database, with explicit quotas and token-checked
-- downloads. No public bucket, service-role key, or cross-identity signed URL.
create table pintart_private.academy_materials (
 id uuid primary key default gen_random_uuid(),
 lesson_id uuid not null references pintart_private.academy_lessons(id) on delete restrict,
 title text not null check(length(trim(title)) between 1 and 150),
 pdf bytea not null check(octet_length(pdf) between 5 and 1000000 and substring(pdf from 1 for 5)=convert_to('%PDF-','UTF8')),
 active boolean not null default true,
 created_at timestamptz not null default now()
);
create table pintart_private.academy_certificates (
 id uuid primary key default gen_random_uuid(),
 enrollment_id uuid not null unique references pintart_private.academy_enrollments(id) on delete restrict,
 code uuid not null unique default gen_random_uuid(),
 student text not null,
 course text not null,
 hours numeric(6,2) not null,
 instructor text not null,
 certificate_text text not null,
 issued_on date not null default ((now() at time zone 'America/Sao_Paulo')::date)
);
create index academy_modules_course on pintart_private.academy_modules(course_id,position);
create index academy_lessons_module on pintart_private.academy_lessons(module_id,position);
create index academy_enrollments_client on pintart_private.academy_enrollments(client_id,active);
create index academy_comments_lesson on pintart_private.academy_comments(lesson_id,created_at);
create index academy_materials_lesson on pintart_private.academy_materials(lesson_id);
alter table pintart_private.academy_courses enable row level security;
alter table pintart_private.academy_modules enable row level security;
alter table pintart_private.academy_lessons enable row level security;
alter table pintart_private.academy_enrollments enable row level security;
alter table pintart_private.academy_progress enable row level security;
alter table pintart_private.academy_comments enable row level security;
alter table pintart_private.academy_materials enable row level security;
alter table pintart_private.academy_certificates enable row level security;
revoke all on pintart_private.academy_courses,pintart_private.academy_modules,pintart_private.academy_lessons,pintart_private.academy_enrollments,pintart_private.academy_progress,pintart_private.academy_comments,pintart_private.academy_materials,pintart_private.academy_certificates from public,anon,authenticated;
create function pintart_private.academy_progress_summary(eid uuid,course uuid) returns jsonb
 language sql stable set search_path='' as $$
 select jsonb_build_object('total',count(*) filter(where l.required),'done',count(p.id) filter(where l.required),
 'percent',coalesce(floor(100.0*count(p.id) filter(where l.required)/nullif(count(*) filter(where l.required),0)),0))
 from pintart_private.academy_lessons l join pintart_private.academy_modules m on m.id=l.module_id
 left join pintart_private.academy_progress p on p.lesson_id=l.id and p.enrollment_id=eid
 where m.course_id=course and m.active and l.active
 $$;
create function pintart_private.academy_issue(eid uuid) returns jsonb
 language plpgsql set search_path='' as $$
 declare en pintart_private.academy_enrollments%rowtype; cr pintart_private.academy_courses%rowtype; stats jsonb;
 begin
 select * into strict en from pintart_private.academy_enrollments x where x.id=eid for update;
 select * into strict cr from pintart_private.academy_courses x where x.id=en.course_id;
 stats:=pintart_private.academy_progress_summary(eid,cr.id);
 if en.active and cr.active and (stats->>'total')::integer>0 and (stats->>'percent')::integer>=cr.threshold then
  insert into pintart_private.academy_certificates(enrollment_id,student,course,hours,instructor,certificate_text)
   select en.id,c.name,cr.title,cr.hours,cr.instructor,cr.certificate_text from pintart_core.clients c where c.id=en.client_id
   on conflict(enrollment_id) do nothing;
 end if;
 return (select to_jsonb(x)-'enrollment_id'-'id' from pintart_private.academy_certificates x where x.enrollment_id=eid);
 end $$;
create function pintart_private.academy(token text,action text,args jsonb) returns jsonb
 language plpgsql security definer set search_path='' as $$
 declare s pintart_private.phone_portal_session%rowtype; cid text; cr pintart_private.academy_courses%rowtype;
 en pintart_private.academy_enrollments%rowtype; md pintart_private.academy_modules%rowtype; ls pintart_private.academy_lessons%rowtype;
 mat pintart_private.academy_materials%rowtype; cm pintart_private.academy_comments%rowtype; cert jsonb; raw bytea;
 course_id uuid; module_id uuid; lesson_id uuid; rid uuid; is_admin boolean:=false; activeval boolean;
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
 if action='admin_list' then
  return coalesce((select jsonb_agg(to_jsonb(c)||jsonb_build_object('students',(select count(*) from pintart_private.academy_enrollments x where x.course_id=c.id and x.active)) order by c.position,c.title) from pintart_private.academy_courses c),'[]'::jsonb);
 elsif action='list' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'title',c.title,'description',c.description,'hours',c.hours,'progress',pintart_private.academy_progress_summary(x.id,c.id)) order by c.position,c.title) from pintart_private.academy_enrollments x join pintart_private.academy_courses c on c.id=x.course_id where x.client_id=cid and x.active and c.active),'[]'::jsonb);
 end if;
 course_id:=nullif(args->>'course','')::uuid; module_id:=nullif(args->>'module','')::uuid; lesson_id:=nullif(args->>'lesson','')::uuid;rid:=nullif(args->>'id','')::uuid;
 if is_admin and action='admin_course' then
  if rid is null then
   insert into pintart_private.academy_courses(title,description,hours,threshold,instructor,certificate_text,support_url,position,active)
   values(trim(args->>'title'),coalesce(args->>'description',''),(args->>'hours')::numeric,(args->>'threshold')::integer,trim(args->>'instructor'),coalesce(args->>'certificate_text',''),coalesce(args->>'support_url',''),(args->>'position')::int,coalesce((args->>'active')::boolean,false)) returning * into cr;
  else
   update pintart_private.academy_courses x set title=trim(args->>'title'),description=coalesce(args->>'description',''),hours=(args->>'hours')::numeric,threshold=(args->>'threshold')::int,instructor=trim(args->>'instructor'),certificate_text=coalesce(args->>'certificate_text',''),support_url=coalesce(args->>'support_url',''),position=(args->>'position')::int,active=coalesce((args->>'active')::boolean,false) where x.id=rid returning * into cr;
   if not found then raise exception 'Curso indisponível.' using errcode='22023';end if;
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
  ||case when is_admin then jsonb_build_object('enrollments',coalesce((select jsonb_agg(to_jsonb(x)||jsonb_build_object('name',c.name,'progress',pintart_private.academy_progress_summary(x.id,cr.id),'certificate',exists(select 1 from pintart_private.academy_certificates f where f.enrollment_id=x.id)) order by c.name) from pintart_private.academy_enrollments x join pintart_core.clients c on c.id=x.client_id where x.course_id=cr.id),'[]'::jsonb))
  else jsonb_build_object('progress',pintart_private.academy_progress_summary(en.id,cr.id),'last_lesson',en.last_lesson,'certificate',cert) end;
 elsif action='admin_enroll' then
  if nullif(args->>'client','') is null then raise exception 'Selecione a aluna.' using errcode='22023';end if;
  insert into pintart_private.academy_enrollments(course_id,client_id,active) values(cr.id,args->>'client',coalesce((args->>'active')::boolean,false))
  on conflict on constraint academy_enrollments_course_id_client_id_key do update set active=excluded.active,updated_at=now();
  return jsonb_build_object('ok',true);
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
 end $$;
revoke all on function pintart_private.academy_progress_summary(uuid,uuid),pintart_private.academy_issue(uuid),pintart_private.academy(text,text,jsonb) from public,anon,authenticated;
grant execute on function pintart_private.academy(text,text,jsonb) to anon,authenticated;
create function public.pintart_academy(token text,action text,args jsonb default '{}'::jsonb) returns jsonb
 language sql security invoker set search_path='' return pintart_private.academy(token,action,args);
revoke all on function public.pintart_academy(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.pintart_academy(text,text,jsonb) to anon,authenticated;
CREATE OR REPLACE FUNCTION pintart_private.operational_backup()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare h pintart_private.state_head%rowtype; p jsonb; records jsonb; result jsonb; backup_version integer:=5;
begin
 if (select auth.uid()) is null or not (select pintart_private.is_admin())
    or (select auth.jwt()->>'aal') is distinct from 'aal2'
 then raise exception 'Backup exige acesso administrativo com segundo fator.' using errcode='42501';end if;
 select * into strict h from pintart_private.state_head where id=1;
 if not pintart_core.snapshot_integrity() or (select source_version from pintart_core.sync_cursor where id=1) is distinct from h.version
 then raise exception 'Inconsistência relacional. Backup não gerado.' using errcode='23514';end if;
 p:=pintart_core.reconstruct_state();
 -- Explicit allowlist: no Auth users, tokens, MFA factors, password hashes,
 -- administrative allowlist, internal archive or authentication settings.
 records:=jsonb_build_object(
  'audit',coalesce((select jsonb_agg(to_jsonb(t) order by t.version) from pintart_private.audit t),'[]'::jsonb),
  'automation_alerts',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.automation_alerts t),'[]'::jsonb),
  'cashback_requests',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.cashback_requests t),'[]'::jsonb),
  'customer_access',coalesce((select jsonb_agg(to_jsonb(t) order by t.client_id) from pintart_private.customer_access t),'[]'::jsonb),
  'customer_access_events',coalesce((select jsonb_agg(to_jsonb(t)||jsonb_build_object('id',t.id::text) order by t.id) from pintart_private.customer_access_events t),'[]'::jsonb),
  'financial_month_events',coalesce((select jsonb_agg(to_jsonb(t)||jsonb_build_object('id',t.id::text) order by t.id) from pintart_private.financial_month_events t),'[]'::jsonb),
  'portal_changes',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_changes t),'[]'::jsonb),
  'portal_requests',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_requests t),'[]'::jsonb),
  'portal_waitlist',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_waitlist t),'[]'::jsonb),
  'receipts',coalesce((select jsonb_agg(to_jsonb(t)||jsonb_build_object('receipt_no',t.receipt_no::text) order by t.receipt_no) from pintart_private.receipts t),'[]'::jsonb),
  'phone_identities',coalesce((select jsonb_agg(to_jsonb(t) order by t.client_id) from pintart_private.phone_identities t),'[]'::jsonb),
  'recurring_moves',coalesce((select jsonb_agg(to_jsonb(t) order by t.applied_version,t.id) from pintart_private.recurring_moves t),'[]'::jsonb),
  'customer_details',coalesce((select jsonb_agg(to_jsonb(t) order by t.client_id) from pintart_private.customer_details t),'[]'::jsonb),
  'customer_balance_events',coalesce((select jsonb_agg(to_jsonb(t) order by t.created_at,t.id) from pintart_private.customer_balance_events t),'[]'::jsonb),
  'customer_inspiration_uploads',coalesce((select jsonb_agg((to_jsonb(t)-'photo')||jsonb_build_object('photo_base64',replace(encode(t.photo,'base64'),E'\n','')) order by t.id) from pintart_private.customer_inspiration_uploads t),'[]'::jsonb),
  'customer_inspiration_favorites',coalesce((select jsonb_agg(to_jsonb(t)||jsonb_build_object('id',jsonb_build_array(t.client_id,t.kind,t.source_id)::text) order by t.client_id,t.kind,t.source_id) from pintart_private.customer_inspiration_favorites t),'[]'::jsonb),
  'portal_acknowledgments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_acknowledgments t),'[]'::jsonb),
  'portal_product_events',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_product_events t),'[]'::jsonb),
  'academy_courses',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_courses t),'[]'::jsonb),
  'academy_modules',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_modules t),'[]'::jsonb),
  'academy_lessons',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_lessons t),'[]'::jsonb),
  'academy_enrollments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_enrollments t),'[]'::jsonb),
  'academy_progress',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_progress t),'[]'::jsonb),
  'academy_comments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_comments t),'[]'::jsonb),
  'academy_materials',coalesce((select jsonb_agg((to_jsonb(t)-'pdf')||jsonb_build_object('pdf_base64',replace(encode(t.pdf,'base64'),E'\n','')) order by t.id) from pintart_private.academy_materials t),'[]'::jsonb),
  'academy_certificates',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_certificates t),'[]'::jsonb)
 );
 -- Preserve compatibility for the currently deployed v4 UI while no v5
 -- records exist. Once new records exist, never silently omit them.
 if jsonb_array_length(records->'academy_courses')>0 then
 backup_version:=6;
 else
 records:=records-'academy_courses'-'academy_modules'-'academy_lessons'-'academy_enrollments'-'academy_progress'-'academy_comments'-'academy_materials'-'academy_certificates';
 if jsonb_array_length(records->'portal_acknowledgments')=0 and jsonb_array_length(records->'portal_product_events')=0 then
   records:=records-'portal_acknowledgments'-'portal_product_events';
   backup_version:=4;
 end if;
 end if;
 result:=jsonb_build_object('source','cloud','scope','operational','schemaVersion',backup_version,'version',h.version,
  'capturedAt',statement_timestamp(),'payload',p,'records',records,
  'counts',(select jsonb_object_agg(k,jsonb_array_length(v)) from jsonb_each(records) e(k,v)));
 -- Keep an explicit size ceiling well below client-side encrypted-file limit.
 if octet_length(result::text)>60000000 then
   raise exception 'Cópia operacional muito grande. Solicite exportação administrativa do banco.' using errcode='54000';end if;
 return result;
end $function$
;

