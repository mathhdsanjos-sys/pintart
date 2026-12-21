-- Rollback synthetic clients, service, receipts, and all related state changes.
do $test$
declare p jsonb; v integer; admin_id uuid; sid uuid; other uuid:=gen_random_uuid();
 claims text; d date:=(now() at time zone 'America/Sao_Paulo')::date; hist date:=date '2001-01-01'; rid uuid:=gen_random_uuid(); args jsonb; q jsonb; receipt jsonb;
begin
 select payload,version into strict p,v from public.pintart_state where id=1;
 select user_id into strict admin_id from pintart_private.admins limit 1;
 select id into strict sid from auth.sessions where user_id=admin_id order by created_at desc limit 1;
 claims:=jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2','session_id',sid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text;
 begin
  insert into auth.users(id,email,email_confirmed_at,role,aud) values(other,'receipt-fixture@example.invalid',now(),'authenticated','authenticated');
  p:=p||jsonb_build_object('clients',(p->'clients')||jsonb_build_array(jsonb_build_object('id','receipt_fixture_c','name','Cliente Fictícia','email','receipt-fixture@example.invalid','cashback',0,'noshow',0,'consent',false)),
   'services',(p->'services')||'[{"id":"receipt_fixture_s","name":"Manutenção em gel","price":100,"duration":60,"active":true}]'::jsonb,
   'appointments',(p->'appointments')||jsonb_build_array(jsonb_build_object('id','receipt_fixture_a','client','receipt_fixture_c','service','receipt_fixture_s','date',hist,'completedAt',hist,'time','09:00','duration',60,'price',100,'status','Concluído','extras',0,'cost',0,'paymentMethod','Pix')),
   'ledger',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','receipt_fixture_l','date',hist,'type','Entrada','status','Pago','method','Pix','amount',100,'appointmentId','receipt_fixture_a')));
  perform set_config('request.jwt.claims',claims,true);
  perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));
  set constraints all immediate;
  execute 'set local role authenticated';
  args:=jsonb_build_object('id',rid,'client_id','receipt_fixture_c','service_id','receipt_fixture_s','payment_date',d,'service_date',d,'amount','100.50','payment_method','Pix','issuer_name','Pintart Esmalteria','issuer_professional','Raquel','note','Fixture sintético','confirmed',true);
  begin perform public.pintart_receipts('issue',args||'{"confirmed":false}');raise exception 'unconfirmed issuance accepted';exception when invalid_parameter_value then null;end;
  begin perform public.pintart_receipts('issue',args||'{"appointment_id":"nonexistent"}');raise exception 'invalid appointment accepted';exception when invalid_parameter_value then null;end;
  q:=public.pintart_receipts('issue',args);receipt:=q->'receipt';
  if receipt->>'client_name'<>'Cliente Fictícia' or receipt->>'service_name'<>'Manutenção em gel' or (receipt->>'amount')::numeric<>100.50 or receipt->>'receipt_no' is null then raise exception 'issuance invalid';end if;
  q:=public.pintart_receipts('issue',args);
  if q->'receipt'<>receipt then raise exception 'retry changed receipt';end if;
  q:=public.pintart_receipts('list',jsonb_build_object('year',extract(year from d)::integer));
  if not exists(select 1 from jsonb_array_elements(q->'rows') x where x->>'id'=rid::text) then raise exception 'missing list row';end if;
  q:=public.pintart_operational_backup();
  if (q->>'schemaVersion')::int not between 4 and 10 or not exists(select 1 from jsonb_array_elements(q#>'{records,receipts}') x where x->>'id'=rid::text) then raise exception 'missing backup row';end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal1')::text,true);
  begin perform public.pintart_receipts('get',jsonb_build_object('id',rid));raise exception 'AAL1 exposure';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',other,'role','authenticated','aal','aal2')::text,true);
  begin perform public.pintart_receipts('get',jsonb_build_object('id',rid));raise exception 'client exposure';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims',claims,true);
  begin perform * from pintart_private.receipts;raise exception 'direct access accepted';exception when insufficient_privilege then null;end;
  q:=public.pintart_receipts('void',jsonb_build_object('id',rid,'reason','Fixture cancelado'));
  if q#>>'{receipt,void_reason}'<>'Fixture cancelado' or q#>>'{receipt,voided_at}' is null or q->'contact'<>'{}'::jsonb then raise exception 'void invalid';end if;
  q:=public.pintart_receipts('get',jsonb_build_object('id',rid));
  if q#>>'{receipt,voided_at}' is null then raise exception 'history lost';end if;
  args:=args||jsonb_build_object('id',gen_random_uuid(),'appointment_id','receipt_fixture_a','service_date',hist,'amount','100.00');
  q:=public.pintart_receipts('issue',args);
  if q#>>'{receipt,appointment_id}'<>'receipt_fixture_a' then raise exception 'appointment linkage failed';end if;
  begin perform public.pintart_receipts('issue',args||jsonb_build_object('id',gen_random_uuid()));raise exception 'duplicate appointment receipt accepted';exception when unique_violation then null;end;
  perform public.pintart_receipts('void',jsonb_build_object('id',q#>>'{receipt,id}','reason','Fixture cancelado'));
  q:=public.pintart_receipts('issue',args||jsonb_build_object('id',gen_random_uuid()));
  if q#>>'{receipt,appointment_id}'<>'receipt_fixture_a' or q#>>'{receipt,voided_at}' is not null then raise exception 'reissue after cancellation failed';end if;
  raise exception 'rollback fixture' using errcode='P0004';
 exception when sqlstate 'P0004' then null;end;
 execute 'reset role';
 if exists(select 1 from pintart_private.receipts where id=rid) or (select version from public.pintart_state where id=1)<>v then raise exception 'fixture rollback failed';end if;
end $test$;
select 'receipts_fixture_pass' as result;
