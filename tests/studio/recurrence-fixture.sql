-- Synthetic recurring appointments, approvals and conflicts. No customer correspondence is sent.
do $test$
declare p jsonb; v integer; initial_v integer; admin_id uuid; sid uuid; claims text; seq text:='rec-fixture-seq'; c text:='rec-fixture-client'; svc text:='rec-fixture-service'; d date; q jsonb; plan jsonb; original jsonb; meta jsonb;
begin
 select version,payload into strict v,p from public.pintart_state where id=1;initial_v:=v;
 select user_id into strict admin_id from pintart_private.admins limit 1;
 select id into strict sid from auth.sessions where user_id=admin_id order by created_at desc limit 1;
 claims:=jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2','session_id',sid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text;
 select x::date into d from generate_series(current_date+500,current_date+900,interval '10 days') x where not exists(select 1 from pintart_core.appointments a where a.appointment_date between x::date and x::date+7) limit 1;
 if d is null then raise exception 'No free synthetic test date';end if;
 begin
  perform set_config('request.jwt.claims',claims,true);
  meta:=jsonb_build_object('id',seq,'client',c,'service',svc,'start',d,'end',d+90,'weekday',extract(dow from d)::integer,'frequency',4,'time','09:00','createdAt',now(),'endedAt','');
  original:=jsonb_build_object('id','rec-a1','client',c,'service',svc,'date',d,'time','09:00','duration',60,'price',100,'status','Pendente','extras',0,'notes','','recurrenceId',seq);
  p:=p||jsonb_build_object('clients',(p->'clients')||jsonb_build_array(jsonb_build_object('id',c,'name','Cliente Recorrência Fixture','email','recurrence-fixture@example.invalid','cashback',0,'noshow',0,'consent',false)),
   'services',(p->'services')||jsonb_build_array(jsonb_build_object('id',svc,'name','Serviço Fixture','price',100,'duration',60,'active',true)),
   'appointments',(p->'appointments')||jsonb_build_array(original,original||jsonb_build_object('id','rec-a2','date',d+4), (original-'recurrenceId')||jsonb_build_object('id','rec-conflict','date',d+1,'status','Confirmado')),
   'recurrences',coalesce(p->'recurrences','[]'::jsonb)||jsonb_build_array(meta),
   'recurrencePlans',coalesce(p->'recurrencePlans','[]'::jsonb),
   'settings',(p->'settings')||'{"start":"09:00","end":"18:00"}'::jsonb);
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));v:=v+1;p:=q->'payload';
  set constraints all immediate;
  if not exists(select 1 from pintart_core.appointments where id='rec-a1' and status='Pendente') then raise exception 'prebooking missing';end if;
  plan:=jsonb_build_object('id','rec-test-plan','sequenceId',seq,'createdAt',now(),'moves',jsonb_build_array(jsonb_build_object('appointmentId','rec-a1','oldDate',d,'oldTime','09:00','newDate',d+1,'newTime','09:00')),'add','[]'::jsonb,'cancel','[]'::jsonb,'meta',null);
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('recurrencePlans',jsonb_build_array(plan)),'remove','[]'::jsonb));v:=v+1;p:=q->'payload';
  if not exists(select 1 from pintart_core.appointments where id='rec-a1' and appointment_date=d) then raise exception 'proposal moved before confirmation';end if;
  begin perform public.pintart_recurring_approve('rec-test-plan',v);raise exception 'occupied slot accepted';exception when check_violation or exclusion_violation then null;end;
  if (select version from pintart_private.state_head where id=1)<>v or exists(select 1 from pintart_private.recurring_moves where plan_id='rec-test-plan') then raise exception 'partial conflict write';end if;
  plan:=plan||jsonb_build_object('moves',jsonb_build_array(jsonb_build_object('appointmentId','rec-a1','oldDate',d,'oldTime','09:00','newDate',d+2,'newTime','10:00')),
     'add',jsonb_build_array(original||jsonb_build_object('id','rec-a3','date',d+6,'status','Confirmado')),
     'cancel',jsonb_build_array('rec-a2'),'meta',meta||jsonb_build_object('frequency',2,'time','10:00'));
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('recurrencePlans',jsonb_build_array(plan)),'remove','[]'::jsonb));v:=v+1;p:=q->'payload';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal1')::text,true);
  begin perform public.pintart_recurring_approve('rec-test-plan',v);raise exception 'AAL1 approval accepted';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims',claims,true);
  q:=public.pintart_recurring_approve('rec-test-plan',v);v:=v+1;
  if q->>'version'<>v::text or not exists(select 1 from pintart_core.appointments where id='rec-a1' and appointment_date=d+2 and start_time=time '10:00' and status='Confirmado')
     or not exists(select 1 from pintart_core.appointments where id='rec-a2' and status='Cancelado') or not exists(select 1 from pintart_core.appointments where id='rec-a3' and status='Confirmado')
     or not exists(select 1 from pintart_private.recurring_moves where plan_id='rec-test-plan' and applied_version=v)
     or not pintart_core.snapshot_integrity() then raise exception 'approved recurrence invalid';end if;
  q:=public.pintart_operational_backup();
  if (q->>'schemaVersion')::int not between 4 and 10 or not exists(select 1 from jsonb_array_elements(q#>'{records,recurring_moves}') x where x->>'plan_id'='rec-test-plan') then raise exception 'recurrence audit absent from backup';end if;
  raise exception 'rollback fixtures' using errcode='P0004';
 exception when sqlstate 'P0004' then null;end;
 if (select version from pintart_private.state_head where id=1)<>initial_v or exists(select 1 from pintart_core.clients where id=c) then raise exception 'fixture rollback failed';end if;
end $test$;
select 'recurrence_fixture_pass' as result;
