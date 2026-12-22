-- Invite only from explicit administrative release or a paid sale configured to release.
-- No enrollment/notification changes during migration; no background backfill.
alter table pintart_private.email_outbox drop constraint email_outbox_kind_check;
alter table pintart_private.email_outbox add constraint email_outbox_kind_check check (kind in ('confirmation','cancellation','reschedule','reminder_24h','reminder_2h','maintenance_7d','maintenance_due','maintenance_3d','academy_invite'));

create or replace function pintart_private.academy_student_code(cid text) returns text
language sql immutable strict set search_path='' as $$
 select 'PTA-'||upper(substr(encode(sha256(convert_to('pintart-student-v1:'||cid,'UTF8')),'hex'),1,20))
$$;

create or replace function pintart_private.academy_invite_text(cid text, course_title text) returns text
language sql immutable strict set search_path='' as $$
 select 'Olá! Seu acesso ao curso '||course_title||' da Pintart Esmalteria foi liberado.'||E'\n\nCódigo de aluna: '||pintart_private.academy_student_code(cid)||E'\n\nComo acessar:\n1. Abra https://pintart-seven.vercel.app/cliente\n2. Entre com o telefone cadastrado (inclua +55 e DDD) e sua data de nascimento.\n3. Selecione Meus cursos e abra o curso liberado.\n\nO código identifica sua matrícula; não é uma senha. Não compartilhe sua data de nascimento. Em caso de dúvida, fale com Raquel.\nPintart Esmalteria'
$$;

create or replace function pintart_private.academy_invite_status(eid uuid) returns text
language sql stable set search_path='' as $$
 select coalesce((select o.status from pintart_private.email_outbox o where o.event_key='academy_invite:'||eid::text),'not_queued')
$$;

create or replace function pintart_private.queue_academy_invite(eid uuid) returns void
language plpgsql set search_path='' as $$
declare e pintart_private.academy_enrollments%rowtype; recipient text;
begin
 select x.* into e from pintart_private.academy_enrollments x join pintart_private.academy_courses c on c.id=x.course_id where x.id=eid and x.active and c.active;
 if not found or not pintart_private.email_eligible(e.client_id,false) or not pintart_private.phone_identity_enabled(e.client_id) then return; end if;
 select c.email into recipient from pintart_core.clients c where c.id=e.client_id;
 insert into pintart_private.email_outbox(event_key,kind,client_id,recipient_hash,scheduled_at,expires_at)
 values('academy_invite:'||eid::text,'academy_invite',e.client_id,encode(sha256(convert_to(recipient,'UTF8')),'hex'),now(),now()+interval '7 days')
 on conflict(event_key) do update set status='queued',recipient_hash=excluded.recipient_hash,scheduled_at=excluded.scheduled_at,expires_at=excluded.expires_at,completed_at=null,reason=null
 where email_outbox.status='skipped' and email_outbox.attempted_at is null;
end $$;

revoke all on function pintart_private.academy_student_code(text),pintart_private.academy_invite_text(text,text),pintart_private.academy_invite_status(uuid),pintart_private.queue_academy_invite(uuid) from public,anon,authenticated,service_role;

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

CREATE OR REPLACE FUNCTION pintart_private.course_sales(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=auth.uid(); d date:=(now() at time zone 'America/Sao_Paulo')::date;
 s pintart_private.academy_sales%rowtype; i pintart_private.academy_installments%rowtype; pm pintart_private.academy_payments%rowtype; cr pintart_private.academy_courses%rowtype; cl pintart_core.clients%rowtype; r pintart_private.receipts%rowtype;
 rid uuid; sid uuid; iid uuid; gross numeric; disc numeric; amt numeric; fee numeric; pd date; due date; sd date; num integer; j integer; cents bigint; method text; fee_method text; card text; parts jsonb; proof text; reason text; totalpaid numeric; remaining numeric;
 original pintart_private.academy_payments%rowtype; bal record; adj_id uuid; recovered numeric; replacement uuid;
 p jsonb; q jsonb; out_ledger jsonb; ver integer; nm text; prof text; doc text; nt text;
begin
 if actor is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Vendas de cursos exigem acesso administrativo com segundo fator.' using errcode='42501';end if;
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>24000 then raise exception 'Dados inválidos.' using errcode='22023';end if;
 if action='list' then
  return coalesce((select jsonb_agg(pintart_private.course_sale_summary(x.id) order by x.sale_date desc,x.created_at desc) from pintart_private.academy_sales x where nullif(args->>'course','') is null or x.course_id=(args->>'course')::uuid),'[]'::jsonb);
 elsif action='detail' then
  return pintart_private.course_sale_detail((args->>'sale')::uuid);
 end if;
 if action not in ('create','payment','cancel','receipt','refund','reverse','correct') then raise exception 'Ação inválida.' using errcode='22023';end if;
 -- Same canonical state lock as appointments, ledger and closing operations.
 perform 1 from pintart_private.state_head where id=1 for update;
 select version,payload into strict ver,p from public.pintart_state where id=1;
 if action<>'receipt' and (args->>'version')::integer is distinct from ver then raise exception 'Painel desatualizado. Recarregue os dados antes de confirmar.' using errcode='40001';end if;
 if action='create' then
  rid:=(args->>'id')::uuid;
  if rid is null then raise exception 'Identificador obrigatório.' using errcode='22023';end if;
  if exists(select 1 from pintart_private.academy_sales x where x.id=rid) then raise exception 'Venda já cadastrada. Atualize a lista.' using errcode='23505';end if;
  select * into cr from pintart_private.academy_courses x where x.id=(args->>'course')::uuid for share;
  if not found then raise exception 'Selecione um curso cadastrado.' using errcode='22023';end if;
  select * into cl from pintart_core.clients x where x.id=args->>'client';
  if not found then raise exception 'Selecione uma cliente cadastrada.' using errcode='22023';end if;
  gross:=pintart_private.course_amount(args->>'gross');disc:=pintart_private.course_amount(coalesce(args->>'discount','0'));
  sd:=(args->>'sale_date')::date;due:=(args->>'first_due')::date;num:=(args->>'installments')::integer;method:=args->>'method';
  if gross<=0 or disc>gross or sd is null or sd<date '1900-01-01' or sd>d or due is null or due<sd or due>d+interval '5 years' or num is null or num not between 1 and 12 or method is null or method not in ('Pix','Cartão','Dinheiro','Transferência') or (gross-disc>0 and (gross-disc)*100<num) then raise exception 'Confira valores, datas e parcelas.' using errcode='22023';end if;
  if exists(select 1 from pintart_private.academy_sales x where x.course_id=cr.id and x.client_id=cl.id and x.canceled_at is null) then raise exception 'Já existe venda ativa deste curso para esta cliente.' using errcode='23505';end if;
  insert into pintart_private.academy_sales(id,course_id,client_id,course_name,client_name,sale_date,gross,discount,release_on_paid,note,created_by)
   values(rid,cr.id,cl.id,cr.title,cl.name,sd,gross,disc,coalesce((args->>'release_on_paid')::boolean,false),trim(coalesce(args->>'note','')),actor) returning * into s;
  cents:=((gross-disc)*100)::bigint;
  if cents>0 then
   for j in 1..num loop
    insert into pintart_private.academy_installments(sale_id,installment_no,due_date,amount,method)
     values(s.id,j,(due+(j-1)*interval '1 month')::date,((cents/num)+case when j<=cents%num then 1 else 0 end)/100.0,method);
   end loop;
  end if;
 else
  sid:=(args->>'sale')::uuid;select * into s from pintart_private.academy_sales x where x.id=sid for update;
  if not found then raise exception 'Venda não localizada.' using errcode='22023';end if;
  if s.canceled_at is not null then raise exception 'Venda cancelada.' using errcode='22023';end if;
  if action in ('refund','reverse','correct') then
   select a.* into original from pintart_private.academy_payments a join pintart_private.academy_installments b on b.id=a.installment_id where a.id=(args->>'payment')::uuid and b.sale_id=s.id for update of a;
   if not found then raise exception 'Recebimento não localizado.' using errcode='22023';end if;
   select * into strict bal from pintart_private.course_payment_balances() b where b.payment_id=original.id;
   reason:=trim(coalesce(args->>'reason',''));adj_id:=(args->>'id')::uuid;
   if adj_id is null or length(reason) not between 3 and 300 or args->'confirmed' is distinct from 'true'::jsonb then raise exception 'Confirme o ajuste e informe a justificativa.' using errcode='22023';end if;
   if bal.corrected or bal.net<=0 then raise exception 'Recebimento sem saldo ajustável.' using errcode='22023';end if;
   if action='correct' then
    if bal.adjusted then raise exception 'Recebimento com devolução real não pode ser corrigido.' using errcode='22023';end if;
    replacement:=nullif(args->>'replacement_id','')::uuid;
    insert into pintart_private.academy_payment_adjustments(id,payment_id,kind,adjustment_date,amount,method,payments,fee_method,reason,replacement_payment_id,created_by)
    values(adj_id,original.id,'correction',d,original.amount,original.method,original.payments,original.fee_method,reason,replacement,actor);
   else
    amt:=pintart_private.course_amount(args->>'amount');recovered:=pintart_private.course_amount(coalesce(args->>'fee_recovered','0'));pd:=(args->>'adjustment_date')::date;
    method:=args->>'method';fee_method:=coalesce(nullif(args->>'fee_method',''),'Cartão');parts:=coalesce(args->'payments','[]'::jsonb);proof:=trim(coalesce(args->>'proof_ref',''));
    if amt<=0 or amt>bal.net or recovered>bal.fee_net or pd is null or pd<original.payment_date or pd>d or method is null or method not in ('Pix','Cartão','Dinheiro','Transferência','Misto') or fee_method not in ('Pix','Cartão','Dinheiro','Transferência') or length(proof)>200 then raise exception 'Confira o valor devolvido, taxa recuperada, forma e data.' using errcode='22023';end if;
    if jsonb_typeof(parts) is distinct from 'array' or jsonb_array_length(parts)>4 then raise exception 'Divisão de pagamentos inválida.' using errcode='22023';end if;
    if method='Misto' then perform pintart_private.validate_payment_breakdown(jsonb_build_object('method',method,'amount',amt,'payments',parts));
    elsif jsonb_array_length(parts)<>0 then raise exception 'Divisão só para pagamento misto.' using errcode='22023';end if;
    insert into pintart_private.academy_payment_adjustments(id,payment_id,kind,adjustment_date,amount,method,payments,fee_recovered,fee_method,proof_ref,reason,created_by)
    values(adj_id,original.id,action,pd,amt,method,parts,recovered,fee_method,proof,reason,actor);
   end if;
   update pintart_private.receipts x set voided_at=now(),void_reason=left('Ajuste de pagamento: '||reason,300),voided_by=actor where x.academy_payment_id=original.id and x.voided_at is null;
  end if;
  if action='payment' or (action='correct' and replacement is not null) then
   if args->'confirmed' is distinct from 'true'::jsonb then raise exception 'Confirme o recebimento real.' using errcode='22023';end if;
   rid:=case when action='correct' then replacement else (args->>'id')::uuid end;iid:=case when action='correct' then original.installment_id else (args->>'installment')::uuid end;
   if rid is null then raise exception 'Identificador obrigatório.' using errcode='22023';end if;
   select * into i from pintart_private.academy_installments x where x.id=iid and x.sale_id=s.id for update;
   if not found then raise exception 'Parcela indisponível.' using errcode='22023';end if;
   if exists(select 1 from pintart_private.academy_payments x where x.id=rid) then raise exception 'Recebimento já registrado. Consulte o histórico.' using errcode='23505';end if;
   remaining:=i.amount-coalesce((select sum(b.net) from pintart_private.academy_payments x join pintart_private.course_payment_balances() b on b.payment_id=x.id where x.installment_id=i.id),0);
   amt:=pintart_private.course_amount(args->>'amount');fee:=pintart_private.course_amount(coalesce(args->>'fee','0'));pd:=(args->>'payment_date')::date;
   method:=args->>'method';fee_method:=coalesce(nullif(args->>'fee_method',''),'Cartão');card:=coalesce(args->>'card_kind','');parts:=coalesce(args->'payments','[]'::jsonb);proof:=trim(coalesce(args->>'proof_ref',''));
   if amt<=0 or amt>remaining or fee>amt or pd is null or pd<s.sale_date or pd>d or method is null or method not in ('Pix','Cartão','Dinheiro','Transferência','Misto') or fee_method not in ('Pix','Cartão','Dinheiro','Transferência') or length(proof)>200 or card not in ('','Crédito','Débito') then raise exception 'Confira valor, taxa, formas e data do recebimento.' using errcode='22023';end if;
   if jsonb_typeof(parts) is distinct from 'array' or jsonb_array_length(parts)>4 then raise exception 'Divisão de pagamentos inválida.' using errcode='22023';end if;
   if method='Misto' then
    perform pintart_private.validate_payment_breakdown(jsonb_build_object('method',method,'amount',amt,'payments',parts));
   elsif jsonb_array_length(parts)<>0 then raise exception 'Divisão só para pagamento misto.' using errcode='22023';end if;
   if card<>'' and method<>'Cartão' and not exists(select 1 from jsonb_array_elements(parts) x where x->>'method'='Cartão') then raise exception 'Tipo de cartão incompatível.' using errcode='22023';end if;
   insert into pintart_private.academy_payments(id,installment_id,payment_date,amount,method,payments,card_kind,fee,fee_method,proof_ref,created_by)
    values(rid,i.id,pd,amt,method,parts,card,fee,fee_method,proof,actor);
  elsif action='cancel' then
   reason:=trim(coalesce(args->>'reason',''));
   if length(reason) not between 3 and 300 or exists(select 1 from pintart_private.academy_payments a join pintart_private.academy_installments b on b.id=a.installment_id join pintart_private.course_payment_balances() z on z.payment_id=a.id where b.sale_id=s.id and z.net>0) then raise exception 'Só é possível cancelar venda sem saldo recebido, com justificativa.' using errcode='22023';end if;
   update pintart_private.academy_sales x set canceled_at=now(),canceled_by=actor,cancel_reason=reason where x.id=s.id returning * into s;
  elsif action='receipt' then
   rid:=(args->>'payment')::uuid;
   select a.* into pm from pintart_private.academy_payments a join pintart_private.academy_installments b on b.id=a.installment_id where a.id=rid and b.sale_id=s.id;
   if not found then raise exception 'Recebimento não localizado.' using errcode='22023';end if;
   if exists(select 1 from pintart_private.academy_payment_adjustments a where a.payment_id=pm.id) then raise exception 'Recebimento ajustado: consulte o histórico de recibos.' using errcode='22023';end if;
   select * into r from pintart_private.receipts x where x.academy_payment_id=pm.id and x.voided_at is null;
   if not found then
    if args->'confirmed' is distinct from 'true'::jsonb then raise exception 'Confirme a emissão.' using errcode='22023';end if;
    nm:=trim(coalesce(args->>'issuer_name',''));prof:=trim(coalesce(args->>'issuer_professional',''));doc:=trim(coalesce(args->>'issuer_document',''));
    nt:=trim(coalesce(args->>'note',''));
    select * into i from pintart_private.academy_installments x where x.id=pm.installment_id;
    nt:='Curso · parcela '||i.installment_no||case when pm.method='Misto' then ' · '||(select string_agg(x->>'method'||' R$ '||to_char((x->>'amount')::numeric,'FM999999990D00'),'; ' order by x->>'method') from jsonb_array_elements(pm.payments) x) else '' end||case when pm.card_kind<>'' then ' · Cartão: '||pm.card_kind else '' end||case when nt<>'' then ' · '||nt else '' end;
    if length(nm) not between 1 and 120 or length(prof)>120 or length(doc)>60 or length(nt)>600 then raise exception 'Confira os dados do recibo.' using errcode='22023';end if;
    insert into pintart_private.receipts(id,client_id,service_id,academy_payment_id,client_name,service_name,issuer_name,issuer_professional,issuer_document,service_date,payment_date,amount,payment_method,note,issued_by)
    values(gen_random_uuid(),s.client_id,null,pm.id,s.client_name,'Curso: '||s.course_name,nm,prof,doc,null,pm.payment_date,pm.amount,case when pm.method='Cartão' and pm.card_kind<>'' then 'Cartão de '||lower(pm.card_kind) else pm.method end,nt,actor) returning * into r;
   end if;
   return pintart_private.receipts('get',jsonb_build_object('id',r.id));
  end if;
 end if;
 -- A paid-in-full sale or fully discounted courtesy can release access only if
 -- the administrator explicitly opted in. Never revoke an independent enrollment.
 if action in ('create','payment','correct') and s.canceled_at is null and s.release_on_paid then
  select coalesce(sum(z.net),0) into totalpaid from pintart_private.academy_payments a join pintart_private.academy_installments b on b.id=a.installment_id join pintart_private.course_payment_balances() z on z.payment_id=a.id where b.sale_id=s.id;
  if totalpaid=s.total then
   insert into pintart_private.academy_enrollments(course_id,client_id,active) values(s.course_id,s.client_id,true)
    on conflict on constraint academy_enrollments_course_id_client_id_key do update set active=true,updated_at=now();
   perform pintart_private.queue_academy_invite(e.id) from pintart_private.academy_enrollments e where e.course_id=s.course_id and e.client_id=s.client_id and e.active;
  end if;
 end if;
 if action in ('refund','reverse','correct','cancel') and args->'revoke_access'='true'::jsonb then
  update pintart_private.academy_enrollments e set active=false,updated_at=now() where e.course_id=s.course_id and e.client_id=s.client_id;
 end if;
 select coalesce(jsonb_agg(x order by n),'[]'::jsonb) into out_ledger from jsonb_array_elements(p->'ledger') with ordinality q(x,n)
  where not (x ? 'courseSaleId' and x->>'courseSaleId'=s.id::text);
 out_ledger:=out_ledger||coalesce((select jsonb_agg(x order by x->>'id') from pintart_private.course_ledger_rows() x where x->>'courseSaleId'=s.id::text),'[]'::jsonb);
 q:=pintart_private.admin_state_dispatch('save',jsonb_build_object('version',ver,'patch',jsonb_build_object('ledger',out_ledger),'remove','[]'::jsonb));
 return q||jsonb_build_object('sale',pintart_private.course_sale_detail(s.id));
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.email_payload(o pintart_private.email_outbox)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare c pintart_core.clients%rowtype; a pintart_core.appointments%rowtype; svc text;
  subject text; line text; detail text; plain text; html text; course_title text; is_maintenance boolean:=o.kind like 'maintenance_%';
begin
 if o.expires_at<=now() or not pintart_private.email_eligible(o.client_id,is_maintenance) then return null; end if;
 select * into c from pintart_core.clients where id=o.client_id;
 if not found or encode(sha256(convert_to(c.email,'UTF8')),'hex') is distinct from o.recipient_hash then return null; end if;
 if o.kind='academy_invite' then
   select cr.title into course_title from pintart_private.academy_enrollments en join pintart_private.academy_courses cr on cr.id=en.course_id
    where o.event_key='academy_invite:'||en.id::text and en.client_id=o.client_id and en.active and cr.active;
   if not found or not pintart_private.phone_identity_enabled(o.client_id) then return null;end if;
   return jsonb_build_object('sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
     'replyTo',jsonb_build_object('email','pintartesmalteriaa@gmail.com'),'to',jsonb_build_array(jsonb_build_object('email',c.email)),
     'subject','Pintart | Seu acesso ao curso foi liberado','textContent',pintart_private.academy_invite_text(o.client_id,course_title),
     'tags',jsonb_build_array('pintart-notificacao','academy_invite'),'headers',jsonb_build_object('idempotencyKey',o.id::text));
 end if;
 if is_maintenance then
   if o.maintenance_due is distinct from pintart_private.maintenance_due_date(o.client_id)
      or not pintart_private.email_no_future_booking(o.client_id) then return null; end if;
   subject:='Hora de cuidar das suas unhas | Pintart';
   line:='O período recomendado para sua manutenção está próximo.';
   detail:='Previsão de manutenção: '||to_char(o.maintenance_due,'DD/MM/YYYY')||'. Entre em contato com o estúdio para reservar um horário.';
 else
   select * into a from pintart_core.appointments where id=o.appointment_id and client_id=o.client_id;
   if not found or (a.appointment_date+a.start_time) is distinct from o.slot
      or a.status is distinct from o.expected_status then return null; end if;
   if o.kind<>'cancellation' and (o.slot at time zone 'America/Sao_Paulo')<=now() then return null; end if;
   select s.name into svc from pintart_core.services s where s.id=a.service_id;
   if svc is null then return null; end if;
   detail:='Horário: '||to_char(o.slot,'DD/MM/YYYY "às" HH24:MI')||' (horário de Brasília).';
   case o.kind
     when 'confirmation' then subject:='Agendamento confirmado | Pintart'; line:='Seu atendimento foi confirmado!';
     when 'cancellation' then subject:='Agendamento cancelado | Pintart'; line:='Seu atendimento foi cancelado.';
     when 'reschedule' then subject:='Agendamento reagendado | Pintart'; line:='Seu horário foi atualizado.'; detail:='Horário anterior: '||to_char(o.old_slot,'DD/MM/YYYY "às" HH24:MI')||'. Novo '||lower(detail)||case when a.status='Pendente' then ' A reserva continua pendente de confirmação.' else '' end;
     else subject:='Lembrete de atendimento | Pintart'; line:='Seu atendimento está chegando!';
   end case;
   -- Keep the email succinct: avoid exposing procedure, balances or notes.
 end if;
 plain:='Olá! '||line||E'\n\n'||detail||E'\n\nSe precisar de ajuda, responda a este e-mail.\nPintart Esmalteria';
 html:='<html lang="pt-BR"><body style="margin:0;background:#f7f3ef;color:#182539;font-family:Arial,sans-serif"><div style="padding:32px 12px"><div style="max-width:560px;margin:auto;background:#fffaf6;border:1px solid #e9ddd4;border-radius:12px;padding:32px"><p style="font-family:Georgia,serif;font-size:28px;font-weight:bold;color:#182539;margin:0 0 20px">Pintart</p><h1 style="font-family:Georgia,serif;font-size:23px;margin:0 0 14px">'
 ||line||'</h1><p style="font-size:15px;line-height:1.6">'||detail||'</p><p style="font-size:14px;line-height:1.6">Se precisar de ajuda, responda a este e-mail.</p><p style="color:#74675d;font-size:12px">Pintart Esmalteria</p></div></div></body></html>';
 return jsonb_build_object('sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
   'replyTo',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
   'to',jsonb_build_array(jsonb_build_object('email',c.email)),
   'subject',subject,'textContent',plain,'htmlContent',html,'tags',jsonb_build_array('pintart-notificacao',o.kind),
   'headers',jsonb_build_object('idempotencyKey',o.id::text));
end $function$;

