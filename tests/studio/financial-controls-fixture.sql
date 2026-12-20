-- All records and closure events are reverted in the subtransaction.
do $test$
declare p jsonb; v integer; basev integer; admin_id uuid; fixture_session uuid; other uuid:=gen_random_uuid();
 m date:=(date_trunc('month',now() at time zone 'America/Sao_Paulo')-interval '1 month')::date;
 month_key text:=to_char(m,'YYYY-MM'); today date:=(now() at time zone 'America/Sao_Paulo')::date;
 q jsonb; patch jsonb; r jsonb; fee jsonb; refund jsonb; ordinary jsonb; expected_id text; events_count integer;
begin
 select payload,version into strict p,basev from public.pintart_state where id=1;
 select user_id into strict admin_id from pintart_private.admins limit 1;
 select id into strict fixture_session from auth.sessions where user_id=admin_id order by created_at desc limit 1;
 select count(*) into events_count from pintart_private.financial_month_events;
 begin
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',other,'role','authenticated','aal','aal2')::text,true);
  begin perform public.pintart_admin_state('finance_list',jsonb_build_object('month',month_key));raise exception 'non-admin finance access';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal1')::text,true);
  begin perform public.pintart_admin_state('finance_list',jsonb_build_object('month',month_key));raise exception 'AAL1 finance access';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2','session_id',fixture_session,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text,true);
  r:=jsonb_build_object('id','stage14_receipt','date',m,'type','Entrada','status','Pago','method','Cartão','amount',100,'desc','Recebimento fixture','cat','Serviços','costCenter','Serviços','receiptRef','TEST-001');
  ordinary:=r||'{"id":"stage14_pending","amount":15,"status":"Pendente"}'::jsonb;
  patch:=jsonb_build_object('ledger',(p->'ledger')||jsonb_build_array(r,ordinary));
  q:=public.pintart_admin_state('save',jsonb_build_object('version',basev,'patch',patch,'remove','[]'::jsonb));p:=q->'payload';v:=(q->>'version')::integer;
  if (select x->>'receiptRef' from jsonb_array_elements(p->'ledger') x where x->>'id'='stage14_receipt')<>'TEST-001' then raise exception 'receipt metadata missing';end if;
  fee:=jsonb_build_object('id','stage14_fee','date',m,'type','Saída','status','Pago','method','Cartão','amount',3.75,'desc','Fee fixture','cat','Taxa financeira','costCenter','Taxas financeiras','financeAdjustment','fee','relatedEntryId','stage14_receipt','receiptRef','F-001');
  refund:=jsonb_build_object('id','stage14_refund','date',m,'type','Saída','status','Pago','method','Pix','amount',30,'desc','Refund fixture','cat','Reembolso','costCenter','Reembolsos','financeAdjustment','refund','relatedEntryId','stage14_receipt','receiptRef','R-001');
  patch:=jsonb_build_object('ledger',(p->'ledger')||jsonb_build_array(fee,refund));
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',patch,'remove','[]'::jsonb));p:=q->'payload';v:=(q->>'version')::integer;
  set constraints all immediate;
  if not exists(select 1 from jsonb_array_elements(p->'ledger') x where x->>'id'='stage14_fee' and x->>'financeAdjustment'='fee') then raise exception 'adjustment metadata not reconstructed';end if;
  -- Reject exceeding original receipt, false reference, and alteration.
  begin
   perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('ledger',(p->'ledger')||jsonb_build_array(refund||'{"id":"stage14_over","amount":70.01}'::jsonb)),'remove','[]'::jsonb));
   raise exception 'over-refund accepted';exception when check_violation then null;end;
  begin
   perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('ledger',(p->'ledger')||jsonb_build_array(fee||'{"id":"stage14_bad","relatedEntryId":"nonexistent"}'::jsonb)),'remove','[]'::jsonb));
   raise exception 'nonexistent receipt accepted';exception when check_violation then null;end;
  begin
   perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('ledger',(select jsonb_agg(x) from jsonb_array_elements(p->'ledger') x where x->>'id'<>'stage14_fee')),'remove','[]'::jsonb));
   raise exception 'immutable adjustment deleted';exception when check_violation then null;end;
  begin
   perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('ledger',(select jsonb_agg(case when x->>'id'='stage14_receipt' then x||'{"amount":200}'::jsonb else x end) from jsonb_array_elements(p->'ledger') x)),'remove','[]'::jsonb));
   raise exception 'original receipt modified';exception when check_violation then null;end;
  begin
   perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('ledger',(select jsonb_agg(case when x->>'id'='stage14_pending' then refund||'{"id":"stage14_pending","amount":1}'::jsonb else x end) from jsonb_array_elements(p->'ledger') x)),'remove','[]'::jsonb));
   raise exception 'existing record converted into adjustment';exception when check_violation then null;end;
  begin
   perform public.pintart_admin_state('finance_close',jsonb_build_object('month',to_char(today,'YYYY-MM'),'version',v,'reason','current month'));
   raise exception 'current month closed';exception when invalid_parameter_value then null;end;
  q:=public.pintart_admin_state('finance_close',jsonb_build_object('month',month_key,'version',v,'reason','fixture close','expected_event_id',null));
  expected_id:=q->'events'->0->>'id';
  if q->'events'->0->>'action'<>'close' or (q->'events'->0->'snapshot'->>'received')::numeric<>100 or (q->'events'->0->'snapshot'->>'paid')::numeric<>33.75 then raise exception 'incorrect closure totals: %',q;end if;
  q:=public.pintart_admin_state('finance_report',jsonb_build_object('month',month_key));
  if (q->>'version')::integer<>v or q->'payload' is distinct from p or q->'events'->0->>'id'<>expected_id then raise exception 'report inconsistent';end if;
  begin
   perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('ledger',(p->'ledger')||jsonb_build_array(r||'{"id":"stage14_backdate"}'::jsonb)),'remove','[]'::jsonb));
   raise exception 'closed month accepted backdate';exception when check_violation then null;end;
  if q->'events'->0->>'actor'<>admin_id::text then raise exception 'audit actor missing';end if;
  begin
   perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('ledger',(select jsonb_agg(case when x->>'id'='stage14_pending' then x||'{"status":"Pago"}'::jsonb else x end) from jsonb_array_elements(p->'ledger') x)),'remove','[]'::jsonb));
   raise exception 'closed pending status modified';exception when check_violation then null;end;
  begin
   perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('ledger',(select jsonb_agg(case when x->>'id'='stage14_pending' then x||jsonb_build_object('date',today) else x end) from jsonb_array_elements(p->'ledger') x)),'remove','[]'::jsonb));
   raise exception 'closed entry moved to other month';exception when check_violation then null;end;
  begin
   perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('ledger',(select jsonb_agg(x) from jsonb_array_elements(p->'ledger') x where x->>'id'<>'stage14_pending')),'remove','[]'::jsonb));
   raise exception 'closed entry removed';exception when check_violation then null;end;
  -- A current-month refund can refer to a receipt in a closed month.
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('ledger',(p->'ledger')||jsonb_build_array(refund||jsonb_build_object('id','stage14_current_refund','date',today,'amount',10))),'remove','[]'::jsonb));p:=q->'payload';v:=(q->>'version')::integer;
  begin
   perform public.pintart_admin_state('finance_reopen',jsonb_build_object('month',month_key,'version',v,'reason','stale event','expected_event_id','0'));
   raise exception 'stale event accepted';exception when serialization_failure then null;end;
  q:=public.pintart_admin_state('finance_reopen',jsonb_build_object('month',month_key,'version',v,'reason','fixture reopen','expected_event_id',expected_id));
  if q->'events'->0->>'action'<>'reopen' or q->'events'->1->>'id'<>expected_id then raise exception 'reopening history lost';end if;
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('ledger',(p->'ledger')||jsonb_build_array(r||'{"id":"stage14_after_reopen"}'::jsonb)),'remove','[]'::jsonb));
  if (q->>'version')::integer<>v+1 then raise exception 'month did not unlock';end if;
  execute 'reset role';
  raise exception 'rollback_stage14_fixture' using errcode='P0002';
 exception when no_data_found then
  if sqlerrm<>'rollback_stage14_fixture' then raise;end if;
 end;
 if (select version from pintart_private.state_head)<>basev or (select count(*) from pintart_private.financial_month_events)<>events_count then raise exception 'fixture rollback failed';end if;
end $test$;
select 'stage14_finance_fixture_passed' as result;
