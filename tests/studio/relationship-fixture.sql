-- Transactional fixture. No real client data modified or message sent.
do $test$
declare p jsonb; prior jsonb; q jsonb; v int; orig int; actor uuid; sid uuid; claims text; d date:=(now() at time zone 'America/Sao_Paulo')::date;
 lt timestamp:=date_trunc('minute',now() at time zone 'America/Sao_Paulo')+interval '23 hours 30 minutes';
 c1 text:='rel-fixture-one';c2 text:='rel-fixture-two';a1 text:='rel-fixture-appt'; svc text:='rel-fixture-service';p1 text;p2 text;t1 text;t2 text;rid uuid; euid uuid; denial boolean;
begin
 select version,payload into strict v,p from public.pintart_state where id=1;orig:=v;prior:=p;
 select s.user_id,s.id into strict actor,sid from auth.sessions s join pintart_private.admins a on a.user_id=s.user_id where s.aal='aal2' order by s.updated_at desc limit 1;
 claims:=jsonb_build_object('sub',actor,'role','authenticated','aal','aal2','session_id',sid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text;
 select '+5547'||x::text into p1 from generate_series(900007000,900007100) x where not exists(select 1 from pintart_core.clients c where c.phone='+5547'||x::text) limit 1;
 select '+5548'||x::text into p2 from generate_series(900007000,900007100) x where not exists(select 1 from pintart_core.clients c where c.phone='+5548'||x::text) limit 1;
 begin
 perform set_config('request.jwt.claims',claims,true);
 p:=p||jsonb_build_object(
 'clients',p->'clients'||jsonb_build_array(jsonb_build_object('id',c1,'name','Rel Fixture One','phone',p1,'birth','1990-01-02','email','rel-fixture-one@pintart.invalid','consent',true,'cashback',0,'noshow',0),jsonb_build_object('id',c2,'name','Rel Fixture Two','phone',p2,'birth','1990-01-02','email','rel-fixture-two@pintart.invalid','consent',false,'cashback',0,'noshow',0)),
 'services',p->'services'||jsonb_build_array(jsonb_build_object('id',svc,'name','Rel Fixture Service','price',50,'duration',30,'maintenance',21,'active',true)),
 'appointments',p->'appointments'||jsonb_build_array(jsonb_build_object('id',a1,'client',c1,'service',svc,'date',lt::date,'time',to_char(lt,'HH24:MI'),'duration',30,'price',50,'status','Confirmado','extras',0)),
 'rules',(select jsonb_agg(case when x->>'id'='r1' then x||'{"on":true}'::jsonb else x end) from jsonb_array_elements(p->'rules') x),
 'ledger',p->'ledger'||jsonb_build_array(jsonb_build_object('id','rel-paid-one','date',d,'desc','Rel Fixture','cat','Outros','type','Entrada','amount',100,'status','Pago','method','Misto','payments',jsonb_build_array(jsonb_build_object('method','Pix','amount',60),jsonb_build_object('method','Dinheiro','amount',40))),jsonb_build_object('id','rel-paid-two','date',d,'desc','Rel Fixture','cat','Outros','type','Saída','amount',30,'status','Pago','method','Pix'),jsonb_build_object('id','rel-due','clientId',c1,'date',d-1,'desc','Rel Fixture','cat','Serviços','type','Entrada','amount',25,'status','Pendente','method','Pix')));
 q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));v:=(q->>'version')::int;p:=q->'payload';
 select id into strict rid from pintart_private.relationship_notices where subject_id=a1 and kind='confirmation';
 perform pintart_private.relationship_refresh();perform pintart_private.relationship_refresh();
 if (select count(*) from pintart_private.relationship_notices where subject_id=a1 and kind='reminder_24h')<>1 then raise exception 'Timed reminders missing/duplicate';end if;
 execute 'set local role anon';perform set_config('request.jwt.claims','{"role":"anon"}',true);
 t1:=public.pintart_phone_login(p1,'1990-01-02')->>'token';t2:=public.pintart_phone_login(p2,'1990-01-02')->>'token';
 if t1 is null or t2 is null then raise exception 'Fixture login failed';end if;
 q:=public.pintart_relationship_customer(t1,'list','{}');
 if not exists(select 1 from jsonb_array_elements(q->'rows') n where n->>'id'=rid::text and n->>'title'='Atendimento confirmado' and not n ? 'client_id') then raise exception 'Owner inbox missing or extra fields';end if;
 q:=public.pintart_relationship_customer(t2,'read',jsonb_build_object('id',rid));
 if q->'rows'<>'[]'::jsonb then raise exception 'Cross-customer visibility';end if;
 q:=public.pintart_relationship_customer(t1,'list','{}');
 if not exists(select 1 from jsonb_array_elements(q->'rows') n where n->>'id'=rid::text and n->>'read_at' is null) then raise exception 'Cross-customer read';end if;
 q:=public.pintart_relationship_customer(t1,'read_all','{}');
 if (q->>'unread')::int<>0 then raise exception 'Mark all read failed';end if;
 if public.pintart_relationship_customer('bad','list','{}')->>'session_expired' is distinct from 'true' then raise exception 'Invalid session accepted';end if;
 execute 'reset role';execute 'set local role authenticated';perform set_config('request.jwt.claims',claims,true);
 q:=public.pintart_relationship_admin('preview',jsonb_build_object('id',rid));
 if q->>'phone'<>p1 then raise exception 'Wrong recipient';end if;
 denial:=false;begin perform public.pintart_relationship_admin('sent',jsonb_build_object('id',rid));exception when invalid_parameter_value then denial:=true;end;if not denial then raise exception 'False manual send';end if;
 perform public.pintart_relationship_admin('sent',jsonb_build_object('id',rid,'confirmed',true));
 q:=public.pintart_relationship_admin('list','{}');
 if not exists(select 1 from jsonb_array_elements(q->'rows') x where x->>'id'=rid::text and x->>'manual_sent_at' is not null and x->>'read_at' is not null) then raise exception 'Contact/read audit missing';end if;
 q:=public.pintart_relationship_admin('daily_generate',jsonb_build_object('date',d));
 if not exists(select 1 from jsonb_array_elements(q->'rows') x where x->>'report_date'=d::text and (x#>>'{summary,received}')::numeric=100 and (x#>>'{summary,paid}')::numeric=30 and (x#>>'{summary,balance}')::numeric=70
 and exists(select 1 from jsonb_array_elements(x#>'{summary,methods}') m where m->>'method'='Pix' and (m->>'received')::numeric=60 and (m->>'paid')::numeric=30)) then raise exception 'Daily summary incorrect';end if;
 q:=public.pintart_operational_backup();
 if q->>'schemaVersion'<>'10' or not exists(select 1 from jsonb_array_elements(q#>'{records,relationship_notices}') x where x->>'id'=rid::text) then raise exception 'Backup v10 missing notice';end if;
 execute 'reset role';update pintart_core.appointments set appointment_date=lt::date+1 where id=a1; -- exercise the canonical projection trigger inside rollback-only fixture
 if exists(select 1 from pintart_private.relationship_notices n where n.id=rid and pintart_private.relationship_notice_valid(n)) or not exists(select 1 from pintart_private.relationship_notices n where n.subject_id=a1 and n.kind='reschedule' and pintart_private.relationship_notice_valid(n)) then raise exception 'Stale notice not replaced';end if;
 perform pintart_private.relationship_report(d,true);perform pintart_private.relationship_report(d,true);
 if (select count(*) from pintart_private.relationship_daily_reports where report_date=d and automatic)<>1 then raise exception 'Daily report duplicate';end if;
 execute 'set local role authenticated';perform set_config('request.jwt.claims',jsonb_set(claims::jsonb,'{aal}','"aal1"')::text,true);
 denial:=false;begin perform public.pintart_relationship_admin('list','{}');exception when insufficient_privilege then denial:=true;end;if not denial then raise exception 'AAL1 accepted';end if;
 execute 'reset role';
 if has_table_privilege('anon','pintart_private.relationship_notices','SELECT') or has_table_privilege('authenticated','pintart_private.relationship_daily_reports','UPDATE') then raise exception 'Private table grants';end if;
 raise exception 'rollback' using errcode='P0004';
 exception when sqlstate 'P0004' then null;end;
 if (select version from pintart_private.state_head where id=1)<>orig or (select payload from public.pintart_state where id=1) is distinct from prior or exists(select 1 from pintart_private.relationship_notices where client_id in(c1,c2)) or not pintart_core.snapshot_integrity() then raise exception 'Fixture rollback failed';end if;
end $test$;
select 'relationship_inbox_daily_report_fixture_passed' as result;
