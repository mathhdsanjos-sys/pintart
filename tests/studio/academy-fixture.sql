-- Exercise the deployed RPC using two synthetic phone identities and actual AAL2 roles.
do $test$
declare v int;p jsonb;q jsonb;c1 text:='academy-fixture-one';c2 text:='academy-fixture-two';aid uuid;sid uuid;claims text;p1 text;p2 text;t1 text;t2 text;cid uuid;mid uuid;l1 uuid;l2 uuid;mat uuid;commentid uuid;code text;denied boolean;orig integer;
begin
 select version,payload into strict v,p from public.pintart_state where id=1;orig:=v;
 select s.user_id,s.id into strict aid,sid from auth.sessions s join pintart_private.admins a on a.user_id=s.user_id where s.aal='aal2' order by s.updated_at desc limit 1;
 claims:=jsonb_build_object('sub',aid,'role','authenticated','aal','aal2','session_id',sid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text;
 select '+5547'||x::text into p1 from generate_series(900009000,900009100) x where not exists(select 1 from pintart_core.clients c where c.phone='+5547'||x::text) limit 1;
 select '+5548'||x::text into p2 from generate_series(900009000,900009100) x where not exists(select 1 from pintart_core.clients c where c.phone='+5548'||x::text) limit 1;
 begin
  perform set_config('request.jwt.claims',claims,true);
  p:=p||jsonb_build_object('clients',(p->'clients')||jsonb_build_array(
   jsonb_build_object('id',c1,'name','Academy Fixture One','birth','1990-01-02','phone',p1,'email','academy-fixture-one@pintart.invalid','cashback',0,'noshow',0,'consent',true),
   jsonb_build_object('id',c2,'name','Academy Fixture Two','birth','1990-01-02','phone',p2,'email','academy-fixture-two@pintart.invalid','cashback',0,'noshow',0,'consent',true)));
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));
  execute 'set local role authenticated';
  cid:=(public.pintart_academy('','admin_course','{"title":"Fixture Academy","description":"private description","instructor":"Fixture","hours":4,"threshold":100,"position":1,"active":true}') ->>'id')::uuid;
  mid:=(public.pintart_academy('','admin_module',jsonb_build_object('course',cid,'title','Módulo','position',1,'active',true))->>'id')::uuid;
  l1:=(public.pintart_academy('','admin_lesson',jsonb_build_object('course',cid,'module',mid,'title','Aula 1','position',1,'active',true,'required',true,'video','https://www.youtube-nocookie.com/embed/abcdefghijk'))->>'id')::uuid;
  l2:=(public.pintart_academy('','admin_lesson',jsonb_build_object('course',cid,'module',mid,'title','Aula 2','position',2,'active',true,'required',true))->>'id')::uuid;
  mat:=(public.pintart_academy('','admin_material',jsonb_build_object('course',cid,'lesson',l1,'title','PDF fixture','pdf',encode(convert_to('%PDF-1.4','UTF8'),'base64')))->>'id')::uuid;
  perform public.pintart_academy('','admin_enroll',jsonb_build_object('course',cid,'client',c1,'active',true));
  q:=public.pintart_academy('','admin_detail',jsonb_build_object('course',cid));if jsonb_array_length(q->'modules')<>1 or jsonb_array_length(q->'enrollments')<>1 then raise exception 'Admin detail failed';end if;
  q:=public.pintart_operational_backup();if (q->>'schemaVersion')::int not between 6 and 10 or jsonb_array_length(q#>'{records,academy_materials}')<1 then raise exception 'Backup missing';end if;
  perform set_config('request.jwt.claims',jsonb_set(claims::jsonb,'{aal}','"aal1"')::text,true);
  denied:=false;begin perform public.pintart_academy('','admin_list','{}');exception when insufficient_privilege then denied:=true;end;if not denied then raise exception 'AAL1 accepted';end if;
  execute 'set local role anon';perform set_config('request.jwt.claims','{"role":"anon"}',true);
  t1:=public.pintart_phone_login(p1,'1990-01-02')->>'token';t2:=public.pintart_phone_login(p2,'1990-01-02')->>'token';
  if t1 is null or t2 is null then raise exception 'Login failed';end if;
  if public.pintart_academy('','list','{}')->>'session_expired'<>'true' then raise exception 'Missing token accepted';end if;
  if jsonb_array_length(public.pintart_academy(t1,'list','{}'))<>1 or jsonb_array_length(public.pintart_academy(t2,'list','{}'))<>0 then raise exception 'Enrollment isolation';end if;
  denied:=false;begin perform public.pintart_academy(t2,'download',jsonb_build_object('course',cid,'lesson',l1,'id',mat));exception when insufficient_privilege then denied:=true;end;if not denied then raise exception 'Foreign download accepted';end if;
  q:=public.pintart_academy(t1,'detail',jsonb_build_object('course',cid));if q#>'{modules,0,lessons,0}' ? 'video' then raise exception 'Video in list';end if;
  q:=public.pintart_academy(t1,'lesson',jsonb_build_object('course',cid,'lesson',l1));if q->>'video' not like 'https://www.youtube-nocookie.com/%' or jsonb_array_length(q->'materials')<>1 then raise exception 'Lesson detail failed';end if;
  q:=public.pintart_academy(t1,'download',jsonb_build_object('course',cid,'lesson',l1,'id',mat));if q->>'pdf'<>encode(convert_to('%PDF-1.4','UTF8'),'base64') then raise exception 'Download failed';end if;
  perform public.pintart_academy(t1,'comment',jsonb_build_object('course',cid,'lesson',l1,'body','Dúvida fixture'));
  q:=public.pintart_academy(t1,'lesson',jsonb_build_object('course',cid,'lesson',l1));commentid:=(q#>>'{comments,0,id}')::uuid;
  if q#>>'{comments,0,status}'<>'pending' then raise exception 'Comment not moderated';end if;
  q:=public.pintart_academy(t1,'complete',jsonb_build_object('course',cid,'lesson',l1));if q#>>'{progress,percent}'<>'50' or q->'certificate'<>'null'::jsonb then raise exception 'Incorrect progress or early certificate';end if;
  q:=public.pintart_academy(t1,'complete',jsonb_build_object('course',cid,'lesson',l2));code:=q#>>'{certificate,code}';if q#>>'{progress,percent}'<>'100' or code is null then raise exception 'Certificate missing';end if;
  q:=public.pintart_academy(t1,'complete',jsonb_build_object('course',cid,'lesson',l2));if q#>>'{certificate,code}'<>code then raise exception 'Duplicate certificate';end if;
  if public.pintart_academy('','verify',jsonb_build_object('code',code,'student','Academy Fixture Two'))->>'valid'<>'false' or public.pintart_academy('','verify',jsonb_build_object('code',code,'student','Academy Fixture One'))->>'valid'<>'true' then raise exception 'Verification failed';end if;
  execute 'set local role authenticated';perform set_config('request.jwt.claims',claims,true);
  perform public.pintart_academy('','admin_comment',jsonb_build_object('course',cid,'lesson',l1,'id',commentid,'status','published','reply','Resposta fixture'));
  perform public.pintart_academy('','admin_enroll',jsonb_build_object('course',cid,'client',c2,'active',true));
  execute 'set local role anon';perform set_config('request.jwt.claims','{"role":"anon"}',true);
  q:=public.pintart_academy(t2,'lesson',jsonb_build_object('course',cid,'lesson',l1));if q#>>'{comments,0,reply}'<>'Resposta fixture' or q#>>'{comments,0,author}'<>'Academy' then raise exception 'Published reply missing or full name exposed';end if;
  execute 'set local role authenticated';perform set_config('request.jwt.claims',claims,true);
  perform public.pintart_academy('','admin_enroll',jsonb_build_object('course',cid,'client',c1,'active',false));
  execute 'set local role anon';perform set_config('request.jwt.claims','{"role":"anon"}',true);
  denied:=false;begin perform public.pintart_academy(t1,'lesson',jsonb_build_object('course',cid,'lesson',l1));exception when insufficient_privilege then denied:=true;end;if not denied then raise exception 'Revoked enrollment still has access';end if;
  execute 'reset role';
  if has_table_privilege('anon','pintart_private.academy_materials','SELECT') or has_table_privilege('authenticated','pintart_private.academy_enrollments','SELECT') then raise exception 'Direct access exposed';end if;
  raise exception 'rollback fixture' using errcode='P0004';
 exception when sqlstate 'P0004' then null;end;
 if (select version from pintart_private.state_head where id=1)<>orig or exists(select 1 from pintart_core.clients where id in(c1,c2)) or exists(select 1 from pintart_private.academy_courses where id=cid) then raise exception 'Synthetic data not rolled back';end if;
end $test$;
select 'academy_actual_roles_progress_materials_comments_certificate_backup_pass' as result;
