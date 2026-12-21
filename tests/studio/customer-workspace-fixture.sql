-- Roll back all synthetic rows, appointments, profile details, credits and pictures.
do $test$
declare v int; p jsonb; q jsonb; c1 text:='workspace-fixture-one';c2 text:='workspace-fixture-two';
 aid uuid; sid uuid; admin_claim text; p1 text;p2 text;t1 text;t2 text; rid text; photoid text; waitid text;
 svc text:='workspace-fixture-service'; d date:=(now() at time zone 'America/Sao_Paulo')::date+17;
 evt uuid:=gen_random_uuid(); today date:=(now() at time zone 'America/Sao_Paulo')::date;
 profile jsonb; orig_version int;
begin
 select version,payload into strict v,p from public.pintart_state where id=1;orig_version:=v;
 select s.user_id,s.id into strict aid,sid from auth.sessions s join pintart_private.admins a on a.user_id=s.user_id where s.aal='aal2' order by s.updated_at desc limit 1;
 admin_claim:=jsonb_build_object('sub',aid,'role','authenticated','aal','aal2','session_id',sid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text;
 select '+5547'||x::text into p1 from generate_series(900002000,900002100) x where not exists(select 1 from pintart_core.clients c where c.phone='+5547'||x::text) limit 1;
 select '+5548'||x::text into p2 from generate_series(900002000,900002100) x where not exists(select 1 from pintart_core.clients c where c.phone='+5548'||x::text) limit 1;
 begin
  execute 'reset role';
  perform set_config('request.jwt.claims',admin_claim,true);
  p:=p||jsonb_build_object('clients',(p->'clients')||jsonb_build_array(
   jsonb_build_object('id',c1,'name','Workspace Fixture One','birth','1990-01-02','phone',p1,'email','portal-workspace-one@pintart.invalid','cashback',0,'noshow',0,'consent',true),
   jsonb_build_object('id',c2,'name','Workspace Fixture Two','birth','1990-01-02','phone',p2,'email','portal-workspace-two@pintart.invalid','cashback',0,'noshow',0,'consent',true)),
   'services',(p->'services')||jsonb_build_array(jsonb_build_object('id',svc,'name','Workspace Fixture Service','price',100,'duration',60,'active',true)),
   'gallery',(p->'gallery')||jsonb_build_array(jsonb_build_object('id','workspace-fixture-gallery','name','Referência Fixture','cat','Teste','desc','Teste','active',true,'image','')),
   'appointments',(p->'appointments')||jsonb_build_array(jsonb_build_object('id','workspace-fixture-block','client',c2,'service',svc,'date',d,'time','09:00','duration',60,'price',100,'status','Confirmado','extras',0)),
   'ledger',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','workspace-fixture-overdue','clientId',c1,'date',today-1,'type','Entrada','desc','Fixture','cat','Serviços','amount',25,'status','Pendente','method','Pix')),
   'settings',(p->'settings')||'{"publicOpen":true,"portalWait":true,"portalPriority":false,"waitMinutes":45,"days":"domingo, segunda, terça, quarta, quinta, sexta e sábado","months":3,"start":"09:00","end":"18:00","noShowAction":"Alerta interno","portalAddress":"Rua Teste, 123","portalAdditional":"Estacionamento fixture","portalShowPix":true,"pix":"fixture@example.invalid","pixName":"Fixture","pixCity":"Cidade"}'::jsonb);
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));v:=(q->>'version')::int;
  execute 'set local role anon';
  perform set_config('request.jwt.claims','{"role":"anon"}',true);
  t1:=public.pintart_phone_login(p1,'1990-01-02')->>'token';t2:=public.pintart_phone_login(p2,'1990-01-02')->>'token';
  if t1 is null or t2 is null then raise exception 'Synthetic login unavailable';end if;
  q:=public.pintart_phone_portal(t1,'catalog','{}');
  if q#>>'{content,address}' is distinct from 'Rua Teste, 123' or q#>>'{content,additional}' is distinct from 'Estacionamento fixture' or q#>>'{content,pix}' is distinct from 'fixture@example.invalid' or q#>>'{content,pix_name}' is distinct from 'Fixture' or q#>>'{content,start}' is distinct from '09:00' then raise exception 'Studio projection invalid';end if;
  if public.pintart_phone_portal('bad-token','catalog','{}')->>'session_expired' is distinct from 'true' then raise exception 'Studio catalog unauthenticated';end if;
  if public.pintart_customer_workspace('bad-token','overview','{}')->>'session_expired' is distinct from 'true' then raise exception 'Invalid token accepted';end if;
  q:=public.pintart_customer_workspace(t1,'profile',jsonb_build_object('client_id',c2));
  if q->>'name'<>'Workspace Fixture One' or q ? 'notes' then raise exception 'Profile isolation';end if;
  profile:=jsonb_build_object('name','Workspace Fixture One','phone',p1,'birth','1990-01-02','email','fixture.workspace@example.com','cpf','52998224725','emergency_name','Contato Fixture','emergency_phone',p2);
  q:=public.pintart_customer_workspace(t1,'profile_save',profile);
  if q->>'pending'<>'true' then raise exception 'Profile identification changed without review';end if;
  q:=public.pintart_customer_workspace(t1,'profile','{}');
  if q->>'cpf'<>'***.***.***-25' or q->>'email'<>'' or q#>>'{pending,email}'<>'fixture.workspace@example.com' or q->>'emergency_phone'<>p2 then raise exception 'Profile not saved safely: %',q;end if;
  if public.pintart_customer_workspace(t2,'profile','{}')->>'cpf' is not null then raise exception 'CPF leaked';end if;
  begin perform public.pintart_customer_workspace(t2,'profile_save',profile||jsonb_build_object('name','Workspace Fixture Two','phone',p2,'email',''));raise exception 'Duplicate CPF accepted';exception when invalid_parameter_value then null;end;
  begin perform public.pintart_customer_workspace(t1,'admin_balance_add',jsonb_build_object('client_id',c1,'amount',10));raise exception 'Customer altered credit';exception when insufficient_privilege then null;end;
  q:=public.pintart_customer_workspace(t1,'overview','{}');
  if (q->>'overdue')::numeric<>25 or (q->>'credit')::numeric<>0 or q->'appointments'<>'[]'::jsonb then raise exception 'Overview scope or overdue incorrect: %',q;end if;
  q:=public.pintart_customer_workspace(t2,'overview',jsonb_build_object('client_id',c1));
  if (q->>'overdue')::numeric<>0 or (q->>'credit')::numeric<>0 or not exists(select 1 from jsonb_array_elements(q->'appointments') a where a->>'service'='Workspace Fixture Service') then raise exception 'Second customer scope incorrect';end if;
  perform public.pintart_customer_workspace(t1,'favorite','{"kind":"studio","id":"workspace-fixture-gallery","save":true}');
  -- Small synthetic JPEG envelope, not a real-world image.
  perform public.pintart_customer_workspace(t1,'upload','{"title":"Fixture upload","caption":"Teste","photo":"/9j/2Q==","allow_publish":true}');
  q:=public.pintart_customer_workspace(t1,'inspirations','{}');photoid:=q#>>'{uploads,0,id}';
  if photoid is null or not exists(select 1 from jsonb_array_elements(q->'favorites') f where f->>'id'='workspace-fixture-gallery') then raise exception 'Reference not stored';end if;
  q:=public.pintart_customer_workspace(t2,'inspirations','{}');
  if q->'uploads'<>'[]'::jsonb or q->'favorites'<>'[]'::jsonb or exists(select 1 from jsonb_array_elements(q->'shared') f where f->>'id'=photoid) then raise exception 'Private reference exposed';end if;
  begin perform public.pintart_customer_workspace(t2,'image',jsonb_build_object('id',photoid));raise exception 'Private image leaked';exception when invalid_parameter_value then null;end;
  q:=public.pintart_phone_portal(t1,'wait_join',jsonb_build_object('service_id',svc,'date',d,'period','any','desired_time','09:00'));waitid:=q->>'id';
  if q->>'status'<>'Aguardando' then raise exception 'Occupied exact time not queued: %',q;end if;
  execute 'reset role';
  perform set_config('request.jwt.claims',admin_claim,true);
  execute 'set local role authenticated';
  q:=public.pintart_customer_workspace('','admin_profile',jsonb_build_object('client_id',c1));rid:=q#>>'{pending,request_id}';
  if q->>'cpf'<>'52998224725' or rid is null then raise exception 'Admin profile unavailable';end if;
  q:=public.pintart_customer_workspace('','admin_approve_profile',jsonb_build_object('client_id',c1,'request_id',rid));v:=(q->>'version')::int;
  execute 'reset role';
  if (select email from pintart_core.clients where id=c1)<>'fixture.workspace@example.com' or not pintart_core.snapshot_integrity() then raise exception 'Profile approval not canonical';end if;
  execute 'set local role authenticated';
  q:=public.pintart_customer_workspace('','admin_balance_add',jsonb_build_object('client_id',c1,'amount','-35.00','expected_balance',0,'reason','Fixture debt','event_id',evt));
  if (q->>'overdue')::numeric<>60 or (q->>'balance')::numeric<>-35 then raise exception 'Debt incorrect';end if;
  execute 'set local role authenticated';
  q:=public.pintart_customer_workspace('','admin_balance_add',jsonb_build_object('client_id',c1,'amount','-35.00','expected_balance',0,'reason','Fixture debt','event_id',evt));
  if (q->>'balance')::numeric<>-35 then raise exception 'Duplicate adjustment recorded';end if;
  execute 'set local role authenticated';
  q:=public.pintart_customer_workspace('','admin_balance_add',jsonb_build_object('client_id',c1,'amount','55.00','expected_balance',-35,'reason','Fixture credit','event_id',gen_random_uuid()));
  if (q->>'credit')::numeric<>20 or (q->>'overdue')::numeric<>25 then raise exception 'Credit incorrect';end if;
  perform public.pintart_customer_workspace('','admin_publish',jsonb_build_object('id',photoid,'publish',true));
  execute 'set local role anon';
  perform set_config('request.jwt.claims','{"role":"anon"}',true);
  if public.pintart_customer_workspace(t2,'image',jsonb_build_object('id',photoid))->>'photo' is null then raise exception 'Published image not readable';end if;
  execute 'reset role';
  perform set_config('request.jwt.claims',admin_claim,true);
  q:=public.pintart_admin_state('load','{}');p:=q->'payload';v:=(q->>'version')::int;
  select jsonb_agg(case when a->>'id'='workspace-fixture-block' then a||'{"status":"Cancelado"}'::jsonb else a end order by ord) into q from jsonb_array_elements(p->'appointments') with ordinality x(a,ord);
  perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('appointments',q,'settings',(p->'settings')||'{"portalShowPix":false}'::jsonb),'remove','[]'::jsonb));
  perform pintart_private.refresh_waitlist();
  if not exists(select 1 from pintart_private.portal_waitlist where id::text=waitid and status='Ofertada' and offer_time='09:00'::time) then raise exception 'Exact slot not offered after cancellation';end if;
  execute 'set local role anon';
  perform set_config('request.jwt.claims','{"role":"anon"}',true);
  q:=public.pintart_phone_portal(t1,'catalog','{}');
  if q#>>'{content,pix}' is distinct from '' or q#>>'{content,pix_name}' is distinct from '' or q#>>'{content,address}' is distinct from 'Rua Teste, 123' then raise exception 'Studio Pix hide setting ignored';end if;
  q:=public.pintart_customer_workspace(t1,'overview','{}');if (q->>'credit')::numeric<>20 then raise exception 'Portal balance not synchronized';end if;
  q:=public.pintart_phone_portal(t1,'mine','{}');if not exists(select 1 from jsonb_array_elements(q->'waitlist') f where f->>'id'=waitid and f->>'desired_time'='09:00') then raise exception 'Missing exact time projection';end if;
  q:=public.pintart_phone_portal(t1,'wait_accept',jsonb_build_object('id',waitid));if q->>'status'<>'Aceita' then raise exception 'Exact offer acceptance failed';end if;
  perform public.pintart_customer_workspace(t1,'delete_upload',jsonb_build_object('id',photoid));
  begin perform public.pintart_customer_workspace(t2,'image',jsonb_build_object('id',photoid));raise exception 'Deleted image accessible';exception when invalid_parameter_value then null;end;
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',aid,'role','authenticated','aal','aal1','session_id',sid)::text,true);
  begin perform public.pintart_customer_workspace('','admin_balances','{}');raise exception 'AAL1 allowed';exception when insufficient_privilege then null;end;
  execute 'reset role';
  if has_schema_privilege('anon','pintart_private','USAGE') then raise exception 'Anonymous private schema usage';end if;
  if has_table_privilege('anon','pintart_private.customer_details','SELECT') or has_table_privilege('authenticated','pintart_private.customer_inspiration_uploads','SELECT') then raise exception 'Direct table grants detected';end if;
  raise exception 'rollback fixture' using errcode='P0004';
 exception when sqlstate 'P0004' then null;end;
 if (select version from pintart_private.state_head where id=1)<>orig_version or exists(select 1 from pintart_core.clients where id in (c1,c2)) then raise exception 'Fixture not rolled back';end if;
end $test$;
select 'customer_workspace_actual_roles_and_studio_details_pass' as result;
