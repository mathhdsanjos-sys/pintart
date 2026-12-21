-- Synthetic sale, hybrid/partial payments, receipt, isolation and immutable ledger.
-- Business records are rolled back; receipt identity sequences may have gaps.
do $test$
declare v int;orig int;p jsonb;q jsonb;r jsonb;actor uuid;sid uuid;claims text;cid text:='course-sale-fixture-client';phone text;courseid uuid;saleid uuid:=gen_random_uuid();paymentid uuid:=gen_random_uuid();i1 uuid;i2 uuid;i3 uuid;rid uuid;aid uuid;d date:=(now() at time zone 'America/Sao_Paulo')::date;denied boolean;state_before jsonb;cancel_id uuid:=gen_random_uuid();course2 uuid;token text;
begin
 select version,payload into strict v,p from public.pintart_state where id=1;orig:=v;state_before:=p;
 select s.user_id,s.id into strict actor,sid from auth.sessions s join pintart_private.admins a on a.user_id=s.user_id where s.aal='aal2' order by s.updated_at desc limit 1;
 claims:=jsonb_build_object('sub',actor,'role','authenticated','aal','aal2','session_id',sid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text;
 select '+5547'||x::text into phone from generate_series(900010000,900010100) x where not exists(select 1 from pintart_core.clients c where c.phone='+5547'||x::text) limit 1;
 begin
  perform set_config('request.jwt.claims',claims,true);
  p:=p||jsonb_build_object('clients',(p->'clients')||jsonb_build_array(jsonb_build_object('id',cid,'name','Curso Fixture','birth','1990-01-02','phone',phone,'email','course-sale-fixture@pintart.invalid','cashback',0,'noshow',0,'consent',true)));
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));v:=(q->>'version')::int;
  execute 'set local role authenticated';
  courseid:=(public.pintart_academy('','admin_course','{"title":"Curso Fixture","instructor":"Fixture","hours":5,"threshold":100,"position":1,"active":true}') ->>'id')::uuid;
  course2:=(public.pintart_academy('','admin_course','{"title":"Curso Cancelável","instructor":"Fixture","hours":5,"threshold":100,"position":2,"active":true}') ->>'id')::uuid;
  q:=public.pintart_course_sales('create',jsonb_build_object('id',saleid,'version',v,'course',courseid,'client',cid,'sale_date',d-1,'first_due',d-1,'gross',300,'discount',30,'installments',3,'method','Pix','release_on_paid',true));
  v:=(q->>'version')::int;p:=q->'payload';r:=q->'sale';
  if (r->>'remaining')::numeric<>270 or jsonb_array_length(r->'installments')<>3 or r->>'access_active'<>'false' then raise exception 'Sale schedule incorrect';end if;
  i1:=(r#>>'{installments,0,id}')::uuid;i2:=(r#>>'{installments,1,id}')::uuid;i3:=(r#>>'{installments,2,id}')::uuid;
  if (select sum((x->>'amount')::numeric) from jsonb_array_elements(p->'ledger') x where x->>'courseSaleId'=saleid::text)<>270 then raise exception 'Missing pending ledger';end if;
  denied:=false;begin perform public.pintart_course_sales('create',jsonb_build_object('id',gen_random_uuid(),'version',v,'course',courseid,'client',cid,'sale_date',d,'first_due',d,'gross',300,'discount',0,'installments',1,'method','Pix'));exception when unique_violation then denied:=true;end;if not denied then raise exception 'Duplicate sale';end if;
  denied:=false;begin perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('ledger',(select jsonb_agg(case when x->>'courseSaleId'=saleid::text then x||'{"amount":1}'::jsonb else x end) from jsonb_array_elements(p->'ledger') x)),'remove','[]'::jsonb));exception when check_violation then denied:=true;end;if not denied then raise exception 'Forged course ledger';end if;
  denied:=false;begin perform public.pintart_course_sales('payment',jsonb_build_object('version',v,'sale',saleid,'installment',i1,'id',gen_random_uuid(),'amount',91,'fee',0,'payment_date',d,'method','Pix','confirmed',true));exception when invalid_parameter_value then denied:=true;end;if not denied then raise exception 'Overpayment accepted';end if;
  q:=public.pintart_course_sales('payment',jsonb_build_object('version',v,'sale',saleid,'installment',i1,'id',paymentid,'amount',40,'fee',2,'fee_method','Cartão','payment_date',d,'method','Misto','payments','[{"method":"Pix","amount":25},{"method":"Cartão","amount":15}]'::jsonb,'card_kind','Crédito','confirmed',true));
  v:=(q->>'version')::int;p:=q->'payload';r:=q->'sale';
  if (r->>'paid')::numeric<>40 or (r->>'remaining')::numeric<>230 or (r#>>'{installments,0,remaining}')::numeric<>50 or (r->>'fees')::numeric<>2 or r->>'access_active'<>'false' then raise exception 'Partial calculation invalid';end if;
  if (select sum((x->>'amount')::numeric) from jsonb_array_elements(p->'ledger') x where x->>'courseSaleId'=saleid::text and x->>'courseEntryKind'='paid')<>40
   or (select sum((x->>'amount')::numeric) from jsonb_array_elements(p->'ledger') x where x->>'courseSaleId'=saleid::text and x->>'courseEntryKind'='fee')<>2 then raise exception 'Payment ledger invalid';end if;
  denied:=false;begin perform public.pintart_course_sales('payment',jsonb_build_object('version',v,'sale',saleid,'installment',i1,'id',paymentid,'amount',40,'fee',2,'payment_date',d,'method','Pix','confirmed',true));exception when unique_violation then denied:=true;end;if not denied then raise exception 'Duplicate payment';end if;
  execute 'reset role';
  q:=pintart_private.finance_snapshot(jsonb_build_object('ledger',(select jsonb_agg(x) from jsonb_array_elements(p->'ledger') x where x->>'courseSaleId'=saleid::text),'appointments','[]'::jsonb),date_trunc('month',d)::date);
  if (q->>'fees')::numeric<>2 or (q->>'received')::numeric<>40 or (q->>'paid')::numeric<>2 then raise exception 'Closing snapshot incorrect';end if;
  execute 'set local role anon';perform set_config('request.jwt.claims','{"role":"anon"}',true);
  token:=public.pintart_phone_login(phone,'1990-01-02')->>'token';
  if token is null then raise exception 'Phone login failed';end if;
  q:=public.pintart_customer_workspace(token,'overview','{}');
  if (q->>'ledger_overdue')::numeric<>50 then raise exception 'Course debt missing in customer overview';end if;
  execute 'set local role authenticated';perform set_config('request.jwt.claims',claims,true);
  q:=public.pintart_course_sales('receipt',jsonb_build_object('sale',saleid,'payment',paymentid,'confirmed',true,'issuer_name','Fixture Studio','issuer_professional','Fixture','issuer_document','','note','Teste'));
  rid:=(q#>>'{receipt,id}')::uuid;
  if (q#>>'{receipt,amount}')::numeric<>40 or q#>>'{receipt,payment_method}'<>'Misto' or q#>>'{receipt,service_name}'<>'Curso: Curso Fixture' or q#>>'{receipt,note}' not like '%Pix R$%' then raise exception 'Receipt does not match payment';end if;
  q:=public.pintart_course_sales('receipt',jsonb_build_object('sale',saleid,'payment',paymentid));if q#>>'{receipt,id}'<>rid::text then raise exception 'Duplicate receipt';end if;
  denied:=false;begin perform public.pintart_course_sales('cancel',jsonb_build_object('version',v,'sale',saleid,'reason','Fixture'));exception when invalid_parameter_value then denied:=true;end;if not denied then raise exception 'Paid sale canceled';end if;
  q:=public.pintart_course_sales('payment',jsonb_build_object('version',v,'sale',saleid,'installment',i1,'id',gen_random_uuid(),'amount',50,'fee',0,'payment_date',d,'method','Dinheiro','confirmed',true));v:=(q->>'version')::int;
  q:=public.pintart_course_sales('payment',jsonb_build_object('version',v,'sale',saleid,'installment',i2,'id',gen_random_uuid(),'amount',90,'fee',0,'payment_date',d,'method','Pix','confirmed',true));v:=(q->>'version')::int;
  q:=public.pintart_course_sales('payment',jsonb_build_object('version',v,'sale',saleid,'installment',i3,'id',gen_random_uuid(),'amount',90,'fee',0,'payment_date',d,'method','Pix','confirmed',true));v:=(q->>'version')::int;
  if q#>>'{sale,status}'<>'Quitada' or q#>>'{sale,access_active}'<>'true' or (q#>>'{sale,remaining}')::numeric<>0 then raise exception 'Full payment did not release access';end if;
  if exists(select 1 from jsonb_array_elements(q#>'{payload,ledger}') x where x->>'courseSaleId'=saleid::text and x->>'courseEntryKind'='due') then raise exception 'Pending ledger remains';end if;
  q:=public.pintart_course_sales('create',jsonb_build_object('id',cancel_id,'version',v,'course',course2,'client',cid,'sale_date',d,'first_due',d,'gross',100.01,'discount',0,'installments',3,'method','Pix','release_on_paid',false));v:=(q->>'version')::int;
  if (q#>>'{sale,installments,0,amount}')::numeric<>33.34 or (q#>>'{sale,installments,2,amount}')::numeric<>33.33 then raise exception 'Rounding failed';end if;
  q:=public.pintart_course_sales('cancel',jsonb_build_object('version',v,'sale',cancel_id,'reason','Desistência fixture'));v:=(q->>'version')::int;
  if q#>>'{sale,status}'<>'Cancelada' or exists(select 1 from jsonb_array_elements(q#>'{payload,ledger}') x where x->>'courseSaleId'=cancel_id::text) then raise exception 'Cancellation did not release pending amounts';end if;
  q:=public.pintart_operational_backup();if (q->>'schemaVersion')::int not between 7 and 10 or jsonb_array_length(q#>'{records,academy_payments}')<>4 then raise exception 'Backup missing course payments';end if;
  perform set_config('request.jwt.claims',jsonb_set(claims::jsonb,'{aal}','"aal1"')::text,true);
  denied:=false;begin perform public.pintart_course_sales('list','{}');exception when insufficient_privilege then denied:=true;end;if not denied then raise exception 'AAL1 accepted';end if;
  execute 'set local role anon';perform set_config('request.jwt.claims','{"role":"anon"}',true);
  denied:=false;begin perform public.pintart_course_sales('list','{}');exception when insufficient_privilege then denied:=true;end;if not denied then raise exception 'Anon accepted';end if;
  execute 'reset role';
  if has_table_privilege('anon','pintart_private.academy_payments','SELECT') or has_table_privilege('authenticated','pintart_private.academy_sales','UPDATE') then raise exception 'Direct privilege';end if;
  raise exception 'rollback fixture' using errcode='P0004';
 exception when sqlstate 'P0004' then null;end;
 if (select version from pintart_private.state_head where id=1)<>orig or (select payload from public.pintart_state where id=1) is distinct from state_before or exists(select 1 from pintart_private.academy_sales where id in(saleid,cancel_id)) or exists(select 1 from pintart_core.clients where id=cid) or not pintart_core.snapshot_integrity() then raise exception 'Rollback failed';end if;
end $test$;
select 'course_sales_actual_hybrid_receipt_access_backup_pass' as result;
