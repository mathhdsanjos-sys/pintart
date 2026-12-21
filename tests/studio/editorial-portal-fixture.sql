do $$
declare uid uuid:=gen_random_uuid(); cid text:='editorial_test_client'; out jsonb; p jsonb; d date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 begin
  insert into auth.users(id,email,email_confirmed_at,role,aud) values(uid,'editorial-test@example.invalid',now(),'authenticated','authenticated');
  insert into pintart_core.clients(id,name,email,phone,birth_date,cashback,no_show_count,consent)
  values(cid,'Cliente editorial','editorial-test@example.invalid','+5547999990055','1997-03-05',0,0,false);
  insert into pintart_private.customer_access(client_id,user_id,email,enabled,revision,changed_by)
  values(cid,uid,'editorial-test@example.invalid',true,1,uid);
  insert into pintart_core.services(id,name,category,base_price,duration_minutes,maintenance_days,maximum_days,active,secondary)
  values('editorial_test_service','Alongamento teste','Teste',80,60,21,0,true,false);
  p:=jsonb_build_object('settings',jsonb_build_object('publicOpen',true,'days','domingo,segunda,terca,quarta,quinta,sexta,sabado','months',3),
  'clients',jsonb_build_array(jsonb_build_object('id',cid,'notes','Demoro 30 minutos a mais no procedimento Alongamento teste')));
  out:=pintart_private.portal_quote(p,cid,'editorial_test_service',d);
  if out->>'duration' is distinct from '90' then raise exception 'Portal quote did not add minutes';end if;
  insert into pintart_core.document_properties(section,property,value) values('settings','portalRules','"Regras fictícias"'::jsonb)
  on conflict(section,property) do update set value=excluded.value;
  insert into pintart_core.document_properties(section,property,value) values('settings','internalNotesTest','"PRIVATE_TEST_DO_NOT_EXPOSE"'::jsonb)
  on conflict(section,property) do update set value=excluded.value;
  perform set_config('request.jwt.claim.sub',uid::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role','authenticated','aal','aal1')::text,true);
  out:=public.pintart_portal('catalog','{}');
  if out#>>'{content,rules}' is distinct from 'Regras fictícias' or out::text like '%PRIVATE_TEST_DO_NOT_EXPOSE%' then raise exception 'Editorial data isolation failure';end if;
  raise exception using errcode='P7777',message='rollback editorial fixtures';
 exception when sqlstate 'P7777' then null;end;
end $$;