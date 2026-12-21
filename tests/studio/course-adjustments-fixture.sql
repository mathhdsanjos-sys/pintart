-- Synthetic sale, hybrid/partial payments, receipt, isolation and immutable ledger.
-- Business records are rolled back; receipt identity sequences may have gaps.
do $test$
declare v int;orig int;p jsonb;q jsonb;r jsonb;actor uuid;sid uuid;claims text;cid text:='course-adjustment-fixture-client';phone text;courseid uuid;adj uuid:=gen_random_uuid();oldpid uuid;newpid uuid:=gen_random_uuid();saleid uuid:=gen_random_uuid();paymentid uuid:=gen_random_uuid();i1 uuid;i2 uuid;i3 uuid;rid uuid;aid uuid;d date:=(now() at time zone 'America/Sao_Paulo')::date;denied boolean;state_before jsonb;cancel_id uuid:=gen_random_uuid();course2 uuid;token text;
begin
 select version,payload into strict v,p from public.pintart_state where id=1;orig:=v;state_before:=p;
 select s.user_id,s.id into strict actor,sid from auth.sessions s join pintart_private.admins a on a.user_id=s.user_id where s.aal='aal2' order by s.updated_at desc limit 1;
 claims:=jsonb_build_object('sub',actor,'role','authenticated','aal','aal2','session_id',sid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text;
 select '+5547'||x::text into phone from generate_series(900010000,900010100) x where not exists(select 1 from pintart_core.clients c where c.phone='+5547'||x::text) limit 1;
 begin
  perform set_config('request.jwt.claims',claims,true);
  p:=p||jsonb_build_object('clients',(p->'clients')||jsonb_build_array(jsonb_build_object('id',cid,'name','Curso Fixture','birth','1990-01-02','phone',phone,'email','course-adjustment-fixture@pintart.invalid','cashback',0,'noshow',0,'consent',true)));
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));v:=(q->>'version')::int;
  execute 'set local role authenticated';
  courseid:=(public.pintart_academy('','admin_course','{"title":"Curso Fixture","instructor":"Fixture","hours":5,"threshold":100,"position":1,"active":true}') ->>'id')::uuid;
  course2:=(public.pintart_academy('','admin_course','{"title":"Curso Cancelável","instructor":"Fixture","hours":5,"threshold":100,"position":2,"active":true}') ->>'id')::uuid;
  q:=public.pintart_course_sales('create',jsonb_build_object('id',saleid,'version',v,'course',courseid,'client',cid,'sale_date',d,'first_due',d,'gross',100,'discount',0,'installments',1,'method','Pix','release_on_paid',true));v:=(q->>'version')::int;i1:=(q#>>'{sale,installments,0,id}')::uuid;
  q:=public.pintart_course_sales('payment',jsonb_build_object('version',v,'sale',saleid,'installment',i1,'id',paymentid,'amount',100,'fee',4,'payment_date',d,'method','Cartão','confirmed',true));v:=(q->>'version')::int;
  if q#>>'{sale,access_active}'<>'true' then raise exception 'Expected access';end if;
  q:=public.pintart_course_sales('receipt',jsonb_build_object('sale',saleid,'payment',paymentid,'confirmed',true,'issuer_name','Fixture Studio'));rid:=(q#>>'{receipt,id}')::uuid;
  q:=public.pintart_course_sales('refund',jsonb_build_object('version',v,'sale',saleid,'payment',paymentid,'id',adj,'amount',30,'fee_recovered',1,'adjustment_date',d,'method','Misto','payments','[{"method":"Pix","amount":20},{"method":"Dinheiro","amount":10}]'::jsonb,'reason','Teste parcial','confirmed',true));v:=(q->>'version')::int;p:=q->'payload';r:=q->'sale';
  if (r->>'paid')::numeric<>70 or (r->>'remaining')::numeric<>30 or (r->>'fees')::numeric<>3 or (r->>'refunded')::numeric<>30 or r->>'access_active'<>'true' then raise exception 'Refund calculation or access';end if;
  if r#>>'{installments,0,payments,0,receipt_id}' is not null or r#>>'{installments,0,payments,0,receipt_history_id}'<>rid::text then raise exception 'Receipt not voided';end if;
  if (select sum((x->>'amount')::numeric) from jsonb_array_elements(p->'ledger') x where x->>'courseSaleId'=saleid::text and x->>'courseEntryKind'='refund')<>30 then raise exception 'Refund ledger';end if;
  execute 'reset role';
  q:=pintart_private.finance_snapshot(jsonb_build_object('ledger',(select jsonb_agg(x) from jsonb_array_elements(p->'ledger') x where x->>'courseSaleId'=saleid::text),'appointments','[]'::jsonb),date_trunc('month',d)::date);
  if (q->>'fees')::numeric<>3 or (q->>'refunds')::numeric<>30 or (q->>'received')::numeric<>101 or (q->>'paid')::numeric<>34 then raise exception 'Financial snapshot';end if;
  execute 'set local role authenticated';
  denied:=false;begin perform public.pintart_course_sales('refund',jsonb_build_object('version',v,'sale',saleid,'payment',paymentid,'id',gen_random_uuid(),'amount',71,'adjustment_date',d,'method','Pix','reason','Excesso','confirmed',true));exception when invalid_parameter_value then denied:=true;end;if not denied then raise exception 'Overrefund accepted';end if;
  denied:=false;begin perform public.pintart_course_sales('correct',jsonb_build_object('version',v,'sale',saleid,'payment',paymentid,'id',gen_random_uuid(),'reason','Teste','confirmed',true));exception when invalid_parameter_value then denied:=true;end;if not denied then raise exception 'Correction of adjusted payment accepted';end if;
  denied:=false;begin perform public.pintart_course_sales('receipt',jsonb_build_object('sale',saleid,'payment',paymentid,'confirmed',true,'issuer_name','Fixture Studio'));exception when invalid_parameter_value then denied:=true;end;if not denied then raise exception 'New receipt on adjusted payment';end if;
  q:=public.pintart_course_sales('reverse',jsonb_build_object('version',v,'sale',saleid,'payment',paymentid,'id',gen_random_uuid(),'amount',70,'adjustment_date',d,'method','Cartão','reason','Estorno final','confirmed',true,'revoke_access',true));v:=(q->>'version')::int;
  if (q#>>'{sale,paid}')::numeric<>0 or q#>>'{sale,access_active}'<>'false' then raise exception 'Full refund/access';end if;
  q:=public.pintart_course_sales('cancel',jsonb_build_object('version',v,'sale',saleid,'reason','Devolvida'));v:=(q->>'version')::int;
  if q#>>'{sale,status}'<>'Cancelada' or exists(select 1 from jsonb_array_elements(q#>'{payload,ledger}') x where x->>'courseSaleId'=saleid::text and x->>'courseEntryKind'='due') then raise exception 'Cancellation pending ledger';end if;
  q:=public.pintart_course_sales('create',jsonb_build_object('id',cancel_id,'version',v,'course',course2,'client',cid,'sale_date',d,'first_due',d,'gross',100,'discount',0,'installments',1,'method','Pix','release_on_paid',true));v:=(q->>'version')::int;i2:=(q#>>'{sale,installments,0,id}')::uuid;oldpid:=gen_random_uuid();
  q:=public.pintart_course_sales('payment',jsonb_build_object('version',v,'sale',cancel_id,'installment',i2,'id',oldpid,'amount',50,'fee',2,'payment_date',d,'method','Cartão','confirmed',true));v:=(q->>'version')::int;
  q:=public.pintart_course_sales('correct',jsonb_build_object('version',v,'sale',cancel_id,'payment',oldpid,'id',gen_random_uuid(),'replacement_id',newpid,'amount',30,'fee',0,'payment_date',d,'method','Pix','reason','Valor correto','confirmed',true));v:=(q->>'version')::int;p:=q->'payload';
  if (q#>>'{sale,paid}')::numeric<>30 or (q#>>'{sale,remaining}')::numeric<>70 or exists(select 1 from jsonb_array_elements(p->'ledger') x where x->>'coursePaymentId'=oldpid::text or (x->>'courseSaleId'=cancel_id::text and x->>'type'='Saída')) then raise exception 'Correction produced fake cash flow';end if;
  q:=public.pintart_course_sales('correct',jsonb_build_object('version',v,'sale',cancel_id,'payment',newpid,'id',gen_random_uuid(),'reason','Anulação de erro','confirmed',true));v:=(q->>'version')::int;
  if (q#>>'{sale,paid}')::numeric<>0 or (q#>>'{sale,remaining}')::numeric<>100 then raise exception 'Annulment net';end if;
  q:=public.pintart_operational_backup();if (q->>'schemaVersion')::int not between 8 and 10 or jsonb_array_length(q#>'{records,academy_payment_adjustments}')<>4 then raise exception 'Backup missing adjustments';end if;
  perform set_config('request.jwt.claims',jsonb_set(claims::jsonb,'{aal}','"aal1"')::text,true);
  denied:=false;begin perform public.pintart_course_sales('refund','{}');exception when insufficient_privilege then denied:=true;end;if not denied then raise exception 'AAL1 accepted';end if;
  execute 'set local role anon';perform set_config('request.jwt.claims','{"role":"anon"}',true);
  denied:=false;begin perform public.pintart_course_sales('list','{}');exception when insufficient_privilege then denied:=true;end;if not denied then raise exception 'Anon accepted';end if;
  execute 'reset role';
  if has_table_privilege('anon','pintart_private.academy_payment_adjustments','SELECT') or has_table_privilege('authenticated','pintart_private.academy_payment_adjustments','UPDATE') then raise exception 'Direct privilege';end if;
  raise exception 'rollback fixture' using errcode='P0004';
 exception when sqlstate 'P0004' then null;end;
 if (select version from pintart_private.state_head where id=1)<>orig or (select payload from public.pintart_state where id=1) is distinct from state_before or exists(select 1 from pintart_private.academy_sales where id in(saleid,cancel_id)) or exists(select 1 from pintart_core.clients where id=cid) or not pintart_core.snapshot_integrity() then raise exception 'Rollback failed';end if;
end $test$;
select 'course_adjustment_refund_reverse_correction_backup_pass' as result;
