-- Reversible integration fixture. All customer data, appointments, ledger
-- entries and configuration changes are synthetic and rolled back.
do $fixture$
declare p jsonb; basev integer; ver integer; aid uuid; sid uuid; admin_claim text; d date; d2 date; d3 date;
 today date:=(now() at time zone 'America/Sao_Paulo')::date;
 phone text; tok text; s jsonb; q jsonb; hours jsonb; blocks jsonb; fixed jsonb; l jsonb; ledger jsonb; row jsonb;
 month text:=to_char(today,'YYYY-MM'); due date:=(date_trunc('month',today)+interval '1 month - 1 day')::date; req text; appt text; fixture_cid text:='weekly-fixture-client';
begin
 select payload,version into strict p,basev from public.pintart_state where id=1;
 select a.user_id,s.id into strict aid,sid from pintart_private.admins a join auth.sessions s on s.user_id=a.user_id where s.aal='aal2' order by s.updated_at desc limit 1;
 admin_claim:=jsonb_build_object('sub',aid,'role','authenticated','aal','aal2','session_id',sid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text;
 select g::date into strict d from generate_series(today+8,today+35,'1 day') g
 where not exists(select 1 from pintart_core.appointments a where a.appointment_date between g::date and g::date+2)
 limit 1;
 d2:=d+1;d3:=d+2;
 select '+5547'||x::text into strict phone from generate_series(900004000,900004100) x where not exists(select 1 from pintart_core.clients c where c.phone='+5547'||x::text) limit 1;
 begin
  perform set_config('request.jwt.claims',admin_claim,true);
  select jsonb_object_agg(i::text,jsonb_build_object('enabled',i in (extract(dow from d)::int,extract(dow from d2)::int),'start',case when i=extract(dow from d)::int then '10:15' when i=extract(dow from d2)::int then '15:00' else '09:00' end,'end',case when i=extract(dow from d)::int then '13:15' else '18:00' end)) into hours from generate_series(0,6) i;
  blocks:=jsonb_build_array(jsonb_build_object('id','weekly-fixture-block','date',d,'start','11:15','end','12:15','title','PRIVATE-FIXTURE-COMMITMENT','notes','PRIVATE-FIXTURE-NOTES'));
  fixed:=jsonb_build_array(jsonb_build_object('id','weekly-fixture-fixed','name','Fixture fixed bill','cat','Aluguel','startMonth',month,'dueDay',31,'reminderDays',7,'active',true,'amount',100,'method','Misto','payments','[{"method":"Pix","amount":65},{"method":"Dinheiro","amount":35}]'::jsonb));
  l:=jsonb_build_object('id','weekly-fixture-ledger','date',due,'type','Saída','desc','Fixture rent','cat','Aluguel','costCenter','Despesas fixas','amount',100,'status','A pagar','method','Misto','payments','[{"method":"Pix","amount":65},{"method":"Dinheiro","amount":35}]'::jsonb,'fixedExpenseId','weekly-fixture-fixed','fixedMonth',month,'dueDate',due);
  ledger:=(p->'ledger')||jsonb_build_array(l,jsonb_build_object('id','weekly-fixture-gift','date',today,'type','Saída','desc','Private gift','cat','Presentes de aniversário','costCenter','Relacionamento com clientes','amount',20,'status','Pago','method','Dinheiro','expenseClientId',fixture_cid));
  p:=p||jsonb_build_object('clients',(p->'clients')||jsonb_build_array(jsonb_build_object('id',fixture_cid,'name','Fixture Weekly','birth','1992-03-04','phone',phone,'email','fixture-weekly@example.invalid','cashback',0,'noshow',0,'consent',true)),'services',(p->'services')||'[{"id":"weekly-fixture-service","name":"Fixture weekly service","price":80,"duration":60,"active":true}]'::jsonb,
   'settings',(p->'settings')||jsonb_build_object('weeklyHours',hours,'agendaBlocks',blocks,'fixedExpenses',fixed,'publicOpen',true,'portalWait',true,'portalPriority',false,'months',3,'start','10:15','end','18:00','days','segunda, terça, quarta, quinta, sexta, sábado, domingo','noShowAction','Alerta interno','portalPix',false),
   'ledger',ledger);
  s:=public.pintart_admin_state('save',jsonb_build_object('version',basev,'patch',p,'remove','[]'::jsonb));ver:=(s->>'version')::int;
  if not pintart_core.snapshot_integrity() or not exists(select 1 from pintart_core.ledger_entries where id='weekly-fixture-ledger' and payment_method='Misto' and amount=100) then raise exception 'Relational ledger failed';end if;
  if not exists(select 1 from jsonb_array_elements(s#>'{payload,ledger}') x where x->>'id'='weekly-fixture-ledger' and x->'payments'=l->'payments') then raise exception 'Payment breakdown missing';end if;
  if pintart_private.day_capacity(p,d)<>120 then raise exception 'Blocked capacity should be 120 minutes';end if;
  begin
    perform public.pintart_admin_state('save',jsonb_build_object('version',ver,'patch',jsonb_build_object('ledger',ledger||jsonb_build_array(l||'{"id":"weekly-fixture-duplicate"}'::jsonb)),'remove','[]'::jsonb));
    raise exception 'Duplicate fixed expense accepted';
  exception when check_violation then null;end;
  begin
    row:=l||'{"payments":[{"method":"Pix","amount":70},{"method":"Dinheiro","amount":35}]}'::jsonb;
    perform public.pintart_admin_state('save',jsonb_build_object('version',ver,'patch',jsonb_build_object('ledger',(select jsonb_agg(case when x->>'id'=l->>'id' then row else x end) from jsonb_array_elements(ledger) x)),'remove','[]'::jsonb));
    raise exception 'Invalid split accepted';
  exception when check_violation then null;end;
  execute 'set local role anon';perform set_config('request.jwt.claims','{"role":"anon"}',true);
  tok:=public.pintart_phone_login(phone,'1992-03-04')->>'token';
  if tok is null then raise exception 'Fixture login failed';end if;
  q:=public.pintart_phone_portal(tok,'catalog','{}');
  if q#>'{content,weekly_hours}' is distinct from hours or q::text like '%PRIVATE-FIXTURE%' or q::text like '%Fixture fixed bill%' then raise exception 'Public schedule projection/private fields failed';end if;
  q:=public.pintart_customer_workspace(tok,'overview','{}');
  if (q->>'overdue')::numeric<>0 or q::text like '%Private gift%' then raise exception 'Gift expense exposed as customer balance';end if;
  q:=public.pintart_phone_portal(tok,'slots',jsonb_build_object('date',d,'service_id','weekly-fixture-service'));
  if q->'slots' is distinct from '["10:15","12:15"]'::jsonb then raise exception 'Expected only 10:15 and 12:15, got %',q->'slots';end if;
  q:=public.pintart_phone_portal(tok,'slots',jsonb_build_object('date',d2,'service_id','weekly-fixture-service'));
  if q->'slots'->>0<>'15:00' or q->'slots'->>-1<>'17:00' then raise exception 'Independent day hours failed';end if;
  begin
    perform public.pintart_phone_portal(tok,'slots',jsonb_build_object('date',d3,'service_id','weekly-fixture-service'));
    raise exception 'Closed day accepted';
  exception when invalid_parameter_value then null;end;
  begin
    perform public.pintart_phone_portal(tok,'request',jsonb_build_object('date',d,'time','11:15','service_id','weekly-fixture-service','price',80,'duration',60));
    raise exception 'Blocked direct request accepted';
  exception when invalid_parameter_value then null;end;
  q:=public.pintart_phone_portal(tok,'wait_join',jsonb_build_object('date',d,'desired_time','11:15','period','any','service_id','weekly-fixture-service'));
  if q->>'status'<>'Aguardando' then raise exception 'Blocked interval offered in wait list';end if;
  q:=public.pintart_phone_portal(tok,'request',jsonb_build_object('date',d,'time','10:15','service_id','weekly-fixture-service','price',80,'duration',60));req:=q->>'id';
  execute 'reset role';perform set_config('request.jwt.claims',admin_claim,true);
  q:=public.pintart_portal('admin_decide',jsonb_build_object('id',req,'decision','approve','version',ver));ver:=(q->>'version')::int;
  select id into strict appt from pintart_core.appointments where client_id=fixture_cid and appointment_date=d and start_time='10:15'::time;
  s:=public.pintart_admin_state('load','{}');p:=s->'payload';ver:=(s->>'version')::int;
  begin
   perform public.pintart_admin_state('save',jsonb_build_object('version',ver,'patch',jsonb_build_object('settings',(p->'settings')||jsonb_build_object('agendaBlocks',blocks||jsonb_build_array(jsonb_build_object('id','weekly-fixture-collision','date',d,'start','10:15','end','10:45','title','Collision')))),'remove','[]'::jsonb));
   raise exception 'Personal block collided with reserved visit';
  exception when check_violation then null;end;
  begin
   perform public.pintart_admin_state('save',jsonb_build_object('version',ver,'patch',jsonb_build_object('appointments',(p->'appointments')||jsonb_build_array(jsonb_build_object('id','weekly-fixture-outside','client',fixture_cid,'service','weekly-fixture-service','date',d2,'time','10:00','duration',60,'price',80,'status','Confirmado','extras',0))),'remove','[]'::jsonb));
   raise exception 'Admin booked outside custom schedule';
  exception when check_violation then null;end;
  -- Paid date follows cash; competence and original due date are preserved.
  row:=l||jsonb_build_object('status','Pago','date',today);
  s:=public.pintart_admin_state('save',jsonb_build_object('version',ver,'patch',jsonb_build_object('ledger',(select jsonb_agg(case when x->>'id'=l->>'id' then row else x end) from jsonb_array_elements(p->'ledger') x)),'remove','[]'::jsonb));
  if not exists(select 1 from pintart_core.ledger_entries where id='weekly-fixture-ledger' and status='Pago' and amount=100 and entry_date=today) then raise exception 'Fixed settlement failed';end if;
  if not pintart_core.snapshot_integrity() then raise exception 'Snapshot integrity failed';end if;
  execute 'set local role anon';perform set_config('request.jwt.claims','{"role":"anon"}',true);
  q:=public.pintart_phone_portal(tok,'change_slots',jsonb_build_object('appointment_id',appt,'date',d2));
  if q->'slots'->>0<>'15:00' then raise exception 'Reschedule slot generation failed';end if;
  execute 'reset role';
  raise exception 'weekly_fixed_fixture_rollback' using errcode='P0004';
 exception when sqlstate 'P0004' then
  if sqlerrm<>'weekly_fixed_fixture_rollback' then raise;end if;
 end;
 if (select version from pintart_private.state_head where id=1)<>basev or exists(select 1 from pintart_core.clients where id='weekly-fixture-client') then raise exception 'Fixture rollback failed';end if;
end $fixture$;
select 'weekly_hours_blocks_fixed_finance_pass' as result;
