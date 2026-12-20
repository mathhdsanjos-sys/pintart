-- All changes inside the subtransaction are rolled back, including synthetic users.
do $test$
declare p jsonb; v integer; basev integer; admin_id uuid; fixture_session uuid; cnew uuid:=gen_random_uuid(); cret uuid:=gen_random_uuid();
 today date:=(now() at time zone 'America/Sao_Paulo')::date;
 d date:=today+7; args jsonb; q jsonb; wn jsonb; wr jsonb; res jsonb; s jsonb; near_new jsonb; near_rec jsonb;
begin
 select payload,version into strict p,basev from public.pintart_state where id=1;
 select user_id into strict admin_id from pintart_private.admins limit 1;
 select id into strict fixture_session from auth.sessions where user_id=admin_id order by created_at desc limit 1;
 begin
  insert into auth.users(id,email,email_confirmed_at,role,aud) values
    (cnew,'stage13-new@example.invalid',now(),'authenticated','authenticated'),
    (cret,'stage13-recurring@example.invalid',now(),'authenticated','authenticated');
  p:=p||jsonb_build_object('clients',(p->'clients')||jsonb_build_array(
   jsonb_build_object('id','stage13_new','name','Fixture Nova','email','stage13-new@example.invalid','cashback',0,'noshow',0,'consent',false),
   jsonb_build_object('id','stage13_rec','name','Fixture Recorrente','email','stage13-recurring@example.invalid','cashback',0,'noshow',0,'consent',false)),
   'services',(p->'services')||'[{"id":"stage13_service","name":"Fixture stage 13","price":100,"duration":60,"active":true}]'::jsonb,
   'appointments',(p->'appointments')||jsonb_build_array(
    jsonb_build_object('id','stage13_history','client','stage13_rec','service','stage13_service','date',today-7,'completedAt',today-7,'time','09:00','duration',60,'price',100,'status','Concluído','extras',0,'cost',0,'paymentMethod','Pix')),
   'ledger',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','stage13_income','date',today-7,'type','Entrada','status','Pago','method','Pix','amount',100,'appointmentId','stage13_history')),
   'settings',(p->'settings')||'{"publicOpen":true,"portalWait":true,"portalPriority":true,"priority":50,"priorityReleaseDays":2,"loyalty":false,"waitMinutes":45,"days":"domingo, segunda, terça, quarta, quinta, sexta e sábado","months":3,"start":"09:00","end":"11:00","noShowAction":"Alerta interno"}'::jsonb);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2','session_id',fixture_session,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text,true);
  perform public.pintart_admin_state('save',jsonb_build_object('version',basev,'patch',p,'remove','[]'::jsonb));v:=basev+1;
  set constraints all immediate;
  perform public.pintart_launch('bind',jsonb_build_object('version',v,'client_id','stage13_new','revision',0,'reason','Fixture'));
  perform public.pintart_launch('bind',jsonb_build_object('version',v,'client_id','stage13_rec','revision',0,'reason','Fixture'));
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',cnew,'role','authenticated','aal','aal1')::text,true);
  q:=public.pintart_portal('catalog','{}');
  if q->>'recurring'<>'false' or q->>'priority_enabled'<>'true' then raise exception 'new classification wrong: %',q;end if;
  args:=jsonb_build_object('service_id','stage13_service','date',d);
  q:=public.pintart_portal('slots',args);
  if q->>'priority_limited'<>'true' or jsonb_array_length(q->'slots')<>0 or (q->>'release_date')::date<>d-2 then raise exception 'new advance slots not limited';end if;
  begin
   perform public.pintart_portal('request',args||'{"time":"09:00","price":100,"duration":60}'::jsonb);
   raise exception 'forged direct request accepted';
  exception when invalid_parameter_value then null;end;
  q:=public.pintart_portal('slots',args||jsonb_build_object('date',today+2));
  if jsonb_array_length(q->'slots')<1 then raise exception 'release window not available';end if;
  wn:=public.pintart_portal('wait_join',args||'{"period":"any"}'::jsonb);
  if wn->>'status'<>'Aguardando' then raise exception 'new offer issued too early';end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',cret,'role','authenticated','aal','aal1')::text,true);
  q:=public.pintart_portal('catalog','{}');
  if q->>'recurring'<>'true' then raise exception 'recurring classification wrong';end if;
  q:=public.pintart_portal('slots',args);
  if jsonb_array_length(q->'slots')<1 then raise exception 'recurring unable to browse';end if;
  wr:=public.pintart_portal('wait_join',args||'{"period":"any"}'::jsonb);
  if wr->>'status'<>'Ofertada' then raise exception 'recurring priority not offered';end if;
  if jsonb_array_length(public.pintart_portal('mine','{}')->'waitlist')<>1 then raise exception 'queue isolation failed';end if;
  begin
   perform public.pintart_portal('admin_waitlist','{}');
   raise exception 'customer saw admin waiting list';
  exception when insufficient_privilege then null;end;
  res:=public.pintart_portal('wait_accept',jsonb_build_object('id',wr->>'id'));
  if res->>'status'<>'Aceita' then raise exception 'recurring acceptance failed';end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2','session_id',fixture_session,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text,true);
  q:=public.pintart_portal('admin_waitlist','{}');
  if not exists(select 1 from jsonb_array_elements(q->'waitlist') x where x->>'id'=wn->>'id' and x->>'segment'='new') then raise exception 'admin segment not returned';end if;
  perform public.pintart_portal('admin_decide',jsonb_build_object('id',res->>'request_id','decision','approve','version',v));v:=v+1;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',cnew,'role','authenticated','aal','aal1')::text,true);
  q:=public.pintart_portal('slots',args);
  if jsonb_array_length(q->'slots')<>1 or q->'slots'->>0<>'10:00' then raise exception 'capacity target failed: %',q;end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2','session_id',fixture_session,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text,true);
  q:=public.pintart_portal('admin_wait_refresh','{}');
  if not exists(select 1 from jsonb_array_elements(q->'waitlist') x where x->>'id'=wn->>'id' and x->>'status'='Ofertada' and x->>'offer_time'='10:00') then raise exception 'new queue not released at target: %',q;end if;
  -- Existing live offers must remain usable after editing the target.
  s:=public.pintart_admin_state('load','{}');
  p:=s->'payload';p:=jsonb_set(p,'{settings,priority}','100'::jsonb);
  perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('settings',p->'settings'),'remove','[]'::jsonb));
  perform set_config('request.jwt.claims',jsonb_build_object('sub',cnew,'role','authenticated','aal','aal1')::text,true);
  res:=public.pintart_portal('wait_accept',jsonb_build_object('id',wn->>'id'));
  if res->>'status'<>'Aceita' then raise exception 'previous live offer not honored';end if;
  -- A close-in date is available to both segments. After cancellation, the
  -- older new-client entry should not outrank a recurring entry when enabled.
  perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2','session_id',fixture_session,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text,true);
  s:=public.pintart_admin_state('load','{}');v:=(s->>'version')::integer;p:=s->'payload';
  p:=jsonb_set(p,'{appointments}',(p->'appointments')||jsonb_build_array(jsonb_build_object(
    'id','stage13_near_blocker','client','stage13_new','service','stage13_service','date',today+1,'time','09:00','duration',120,'price',100,'status','Confirmado','extras',0)));
  perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('appointments',p->'appointments'),'remove','[]'::jsonb));v:=v+1;
  args:=args||jsonb_build_object('date',today+1,'period','any');
  perform set_config('request.jwt.claims',jsonb_build_object('sub',cnew,'role','authenticated','aal','aal1')::text,true);
  near_new:=public.pintart_portal('wait_join',args);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',cret,'role','authenticated','aal','aal1')::text,true);
  near_rec:=public.pintart_portal('wait_join',args);
  if near_new->>'status'<>'Aguardando' or near_rec->>'status'<>'Aguardando' then raise exception 'occupied window offered';end if;
  execute 'reset role';
  update pintart_private.portal_waitlist set created_at=now()-interval '1 second' where id=(near_new->>'id')::uuid;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2','session_id',fixture_session,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text,true);
  p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'='stage13_near_blocker' then x||'{"status":"Cancelado"}'::jsonb else x end) from jsonb_array_elements(p->'appointments') x));
  perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('appointments',p->'appointments'),'remove','[]'::jsonb));
  q:=public.pintart_portal('admin_wait_refresh','{}');
  if not exists(select 1 from jsonb_array_elements(q->'waitlist') x where x->>'id'=near_rec->>'id' and x->>'offer_time'='09:00')
    or not exists(select 1 from jsonb_array_elements(q->'waitlist') x where x->>'id'=near_new->>'id' and x->>'offer_time'='10:00')
    then raise exception 'queue group priority incorrect: %',q;end if;
  raise exception 'rollback_stage13_fixture' using errcode='P0002';
 exception when no_data_found then
  if sqlerrm<>'rollback_stage13_fixture' then raise;end if;
 end;
 if (select version from pintart_private.state_head)<>basev or exists(select 1 from auth.users where id in(cnew,cret)) then raise exception 'fixture rollback failed';end if;
end $test$;
select 'stage13_fixture_passed' as result;
