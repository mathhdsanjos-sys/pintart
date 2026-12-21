-- Synthetic test of actual roles, private technical data and persistent review queue.
do $test$
declare base jsonb;p jsonb; q jsonb; v integer; original_v integer; admin_id uuid; sid uuid; claims text; phone text; today date:=(now() at time zone 'America/Sao_Paulo')::date;
 d date; c text:='care-fixture-client'; svc text:='care-fixture-service'; a text:='care-fixture-visit'; next_a text:='care-fixture-future'; exam jsonb; nails jsonb; taskid uuid; other uuid:=gen_random_uuid(); token text; photo text:='nail/care-fixture-visit/L1/00000000-0000-0000-0000-000000000001.jpg'; rejected boolean;
begin
 select payload,version into strict base,original_v from public.pintart_state where id=1;
 select x.user_id,s.id into strict admin_id,sid from pintart_private.admins x join auth.sessions s on s.user_id=x.user_id where s.aal='aal2' order by s.updated_at desc limit 1;
 claims:=jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2','session_id',sid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text;
 select '+5547'||x::text into strict phone from generate_series(900008000,900008100) x where not exists(select 1 from pintart_core.clients c where c.phone='+5547'||x::text) limit 1;
 select g::date into strict d from generate_series(today+8,today+40,'1 day') g where not exists(select 1 from pintart_core.appointments x where x.appointment_date=g::date) limit 1;
 begin
  perform set_config('request.jwt.claims',claims,true);
  p:=base||jsonb_build_object('clients',(base->'clients')||jsonb_build_array(jsonb_build_object('id',c,'name','Care Fixture','phone',phone,'birth','1990-02-03','email','care-fixture@example.invalid','cashback',0,'noshow',0,'consent',true)),
   'services',(base->'services')||jsonb_build_array(jsonb_build_object('id',svc,'name','Aplicação fixture','price',100,'duration',60,'active',true,'application',true)),
   'appointments',(base->'appointments')||jsonb_build_array(jsonb_build_object('id',a,'client',c,'service',svc,'date','2001-01-01','time','09:00','duration',60,'price',100,'status','Confirmado','extras',0)),
   'settings',(base->'settings')||jsonb_build_object('loyalty',false,'weeklyHours',(select jsonb_object_agg(i,jsonb_build_object('enabled',true,'start','00:00','end','23:59')) from generate_series(0,6) i),'agendaExceptions','[]'::jsonb,'agendaBlocks','[]'::jsonb,'careStart','00:00','careEnd','23:59'),
   'rules',(select coalesce(jsonb_agg(x),'[]'::jsonb) from jsonb_array_elements(base->'rules') x where x->>'id' not in ('r4','r5'))||'[{"id":"r4","on":true,"name":"Pós","delayHours":48,"text":"Olá, {{nome_cliente}}! {{procedimento}}"},{"id":"r5","on":true,"name":"Retorno","text":"Novo horário {{link_agendamento}}"}]'::jsonb);
  q:=public.pintart_admin_state('save',jsonb_build_object('version',original_v,'patch',p,'remove','[]'::jsonb));v:=(q->>'version')::int;p:=q->'payload';
  select jsonb_object_agg(hand||i,jsonb_build_object('status',case when hand='L' and i=1 then 'Reparada' else 'Íntegra' end,'size',i::text,'intervention',case when hand='L' and i=1 then 'Remendo' else '' end,'date',case when hand='L' and i=1 then today::text else '' end,'note','PRIVATE-CARE-FIXTURE','photo','')) into nails from unnest(array['L','R']) hand cross join generate_series(1,5) i;
  exam:=jsonb_build_object('id','care-fixture-exam','appointment',a,'client',c,'formatVersion',2,'tech','Molde F1','professional','Fixture professional','color','Fixture cor','mold','Fixture molde','notes','PRIVATE-CARE-FIXTURE','nailsMap',nails,'photoAuthorized',true);
  rejected:=false;begin perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('exam',(p->'exam')||jsonb_build_array(jsonb_set(exam,'{nailsMap}',nails-'L1'))),'remove','[]'::jsonb));exception when check_violation then rejected:=true;end;if not rejected then raise exception 'Incomplete nail map accepted';end if;
  rejected:=false;begin perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('exam',(p->'exam')||jsonb_build_array(jsonb_set(exam,'{client}','"other"'))),'remove','[]'::jsonb));exception when check_violation then rejected:=true;end;if not rejected then raise exception 'Foreign client accepted';end if;
  rejected:=false;begin perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('exam',(p->'exam')||jsonb_build_array(jsonb_set(exam,'{nailsMap,L1,photo}',to_jsonb(photo)))),'remove','[]'::jsonb));exception when check_violation then rejected:=true;end;if not rejected then raise exception 'Nonexistent photo accepted';end if;
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('exam',(p->'exam')||jsonb_build_array(exam)),'remove','[]'::jsonb));v:=(q->>'version')::int;p:=q->'payload';
  p:=p||jsonb_build_object('appointments',(select jsonb_agg(case when x->>'id'=a then x||jsonb_build_object('status','Concluído','completedAt',today,'cost',0,'paymentMethod','Pix') else x end) from jsonb_array_elements(p->'appointments') x),'ledger',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','care-fixture-ledger','date',today,'type','Entrada','status','Pago','method','Pix','amount',100,'appointmentId',a)));
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));v:=(q->>'version')::int;p:=q->'payload';
  if (select count(*) from pintart_private.automation_alerts x where x.subject_id=a and x.kind in ('post_application','retention'))<>2 then raise exception 'Completion should create exactly two tasks';end if;
  if exists(select 1 from pintart_private.automation_alerts x where x.subject_id=a and abs(extract(epoch from ((x.details->>'due_at')::timestamptz-(x.details->>'completed_at')::timestamptz))/3600-case when x.kind='retention' then 2 else 48 end)>0.001) then raise exception 'Timestamp invalid';end if;
  q:=public.pintart_care('list',jsonb_build_object('client',c));if jsonb_array_length(q)<>2 or exists(select 1 from jsonb_array_elements(q) x where x->>'status'<>'scheduled') then raise exception 'Care listing failed';end if;
  select id into strict taskid from pintart_private.automation_alerts x where x.subject_id=a and x.kind='post_application';
  rejected:=false;begin perform public.pintart_care('preview',jsonb_build_object('id',taskid));exception when invalid_parameter_value then rejected:=true;end;if not rejected then raise exception 'Premature preview accepted';end if;
  -- Simulate arrival of both deadlines without changing actual customer data.
  update pintart_private.automation_alerts x set details=jsonb_set(x.details,'{due_at}',to_jsonb(now()-interval '1 minute')) where x.subject_id=a;
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('appointments',(p->'appointments')||jsonb_build_array(jsonb_build_object('id',next_a,'client',c,'service',svc,'date',d,'time','10:00','duration',60,'price',100,'status','Confirmado','extras',0))),'remove','[]'::jsonb));v:=(q->>'version')::int;p:=q->'payload';
  perform pintart_private.refresh_care();
  if not exists(select 1 from pintart_private.automation_alerts x where x.subject_id=a and x.kind='retention' and x.status='obsolete' and x.details->>'reason'='already_booked') then raise exception 'Retention was not canceled';end if;
  perform pintart_private.refresh_automation();
  if not exists(select 1 from pintart_private.automation_alerts x where x.id=taskid and x.status='open') then raise exception 'Daily refresh erased post-sale';end if;
  -- The window includes whole hours except 23:59; check due preview, manual confirmation and outcome.
  if (now() at time zone 'America/Sao_Paulo')::time<'23:59'::time then
   q:=public.pintart_care('preview',jsonb_build_object('id',taskid));
   if q->>'phone'<>phone or q->>'message' not like '%Care%Aplicação fixture%' then raise exception 'Preview failed';end if;
   rejected:=false;begin perform public.pintart_care('sent',jsonb_build_object('id',taskid,'confirmed',false));exception when invalid_parameter_value then rejected:=true;end;if not rejected then raise exception 'Unconfirmed send accepted';end if;
   perform public.pintart_care('sent',jsonb_build_object('id',taskid,'confirmed',true));
   perform public.pintart_care('outcome',jsonb_build_object('id',taskid,'outcome','needs_return','note','PRIVATE-CARE-FIXTURE'));
   q:=public.pintart_care('list',jsonb_build_object('client',c));
   if not exists(select 1 from jsonb_array_elements(q) x where x->>'id'=taskid::text and x->'manual_sent'='true'::jsonb and x#>>'{outcomes,0,outcome}'='needs_return') then raise exception 'Manual delivery and outcome missing';end if;
  end if;
  q:=public.pintart_operational_backup();
  if not exists(select 1 from jsonb_array_elements(q#>'{payload,exam}') x where x->>'id'='care-fixture-exam') or not exists(select 1 from jsonb_array_elements(q#>'{records,automation_alerts}') x where x->>'id'=taskid::text) then raise exception 'Backup omission';end if;
  execute 'set local role anon';perform set_config('request.jwt.claims','{"role":"anon"}',true);
  token:=public.pintart_phone_login(phone,'1990-02-03')->>'token';
  if token is null then raise exception 'Synthetic portal login failed';end if;
  q:=public.pintart_phone_portal(token,'catalog','{}');
  if q::text like '%PRIVATE-CARE-FIXTURE%' then raise exception 'Exam leaked to portal';end if;
  q:=public.pintart_customer_workspace(token,'overview','{}');
  if q::text like '%PRIVATE-CARE-FIXTURE%' then raise exception 'Exam leaked to overview';end if;
  rejected:=false;begin perform public.pintart_care('list','{}');exception when insufficient_privilege then rejected:=true;end;if not rejected then raise exception 'Anon care access';end if;
  execute 'reset role';execute 'set local role authenticated';perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal1')::text,true);
  rejected:=false;begin perform public.pintart_care('list','{}');exception when insufficient_privilege then rejected:=true;end;if not rejected then raise exception 'AAL1 care access';end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',other,'role','authenticated','aal','aal2')::text,true);
  rejected:=false;begin perform public.pintart_care('list','{}');exception when insufficient_privilege then rejected:=true;end;if not rejected then raise exception 'Nonadmin care access';end if;
  execute 'reset role';perform set_config('request.jwt.claims',claims,true);
  if not pintart_core.snapshot_integrity() then raise exception 'Snapshot inconsistent';end if;
  raise exception 'rollback care fixture' using errcode='P0004';
 exception when sqlstate 'P0004' then if sqlerrm<>'rollback care fixture' then raise;end if;end;
 if (select version from pintart_private.state_head where id=1)<>original_v or exists(select 1 from pintart_core.clients x where x.id=c) then raise exception 'Fixture rollback failed';end if;
end $test$;
select 'care_followups_fixture_pass' as result;
