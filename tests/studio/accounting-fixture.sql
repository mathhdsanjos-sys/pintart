-- Exercise the real RPC and storage policy predicate using rollback-only fixture
-- data. Never insert fake storage.objects metadata; a browser/API upload is tested
-- separately with mocked bytes. No business records, files or emails are retained.
do $test$
declare p jsonb; oldp jsonb; q jsonb; f jsonb;r jsonb;v int;orig int;actor uuid;sid uuid;claims text;d date:=(now() at time zone 'America/Sao_Paulo')::date;m text; fid uuid;eid uuid;entry text:='finance-evidence-fixture';other text:='finance-other-fixture'; denied boolean; args jsonb; key text;
begin
 m:=to_char(d,'YYYY-MM');
 select version,payload into strict v,p from public.pintart_state where id=1;orig:=v;oldp:=p;
 select s.user_id,s.id into strict actor,sid from auth.sessions s join pintart_private.admins a on a.user_id=s.user_id where s.aal='aal2' order by s.updated_at desc limit 1;
 claims:=jsonb_build_object('sub',actor,'role','authenticated','aal','aal2','session_id',sid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text;
 begin
  perform set_config('request.jwt.claims',claims,true);
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('ledger',p->'ledger'||jsonb_build_array(
   jsonb_build_object('id',entry,'date',d,'desc','Comprovante fixture','cat','Materiais','type','Saída','amount',70,'status','Pago','method','Misto','payments',jsonb_build_array(jsonb_build_object('method','Pix','amount',40),jsonb_build_object('method','Dinheiro','amount',30)),'costCenter','Materiais e estoque'),
   jsonb_build_object('id',other,'date',d,'desc','Recebimento fixture','cat','Outros','type','Entrada','amount',120,'status','Pago','method','Cartão','costCenter','Outros')
  )),'remove','[]'::jsonb));v:=(q->>'version')::integer;p:=q->'payload';
  execute 'set local role authenticated';
  args:=jsonb_build_object('version',v,'ledger_id',entry,'file_name','comprovante.pdf','file_size',123,'mime','application/pdf','sha256',repeat('a',64),'category','Comprovante','note','fixture');
  denied:=false;begin perform public.pintart_finance_accounting('reserve',args||jsonb_build_object('version',v-1));exception when serialization_failure then denied:=true;end;if not denied then raise exception 'stale reserve';end if;
  denied:=false;begin perform public.pintart_finance_accounting('reserve',args||'{"file_name":"../documento.pdf"}');exception when invalid_parameter_value then denied:=true;end;if not denied then raise exception 'unsafe file name';end if;
  denied:=false;begin perform public.pintart_finance_accounting('reserve',args||'{"file_size":2097153}');exception when invalid_parameter_value then denied:=true;end;if not denied then raise exception 'size accepted';end if;
  f:=public.pintart_finance_accounting('reserve',args);fid:=(f->>'id')::uuid;key:=f->>'object_key';
  if f->>'status'<>'pending' or f->>'object_present'<>'false' or f->>'current_status'<>'original' or f#>>'{ledger_snapshot,id}'<>entry then raise exception 'reservation incorrect: %',f;end if;
  if not pintart_private.finance_evidence_access(key,true) or not pintart_private.finance_evidence_access(key,false) or pintart_private.finance_evidence_access('evidence/other.pdf',true) then raise exception 'object ACL';end if;
  q:=public.pintart_finance_accounting('reserve',args);if q->>'id'<>fid::text then raise exception 'duplicate reservation';end if;
  denied:=false;begin perform public.pintart_finance_accounting('complete',jsonb_build_object('id',fid,'sha256',repeat('a',64)));exception when invalid_parameter_value then denied:=true;end;if not denied then raise exception 'completed without storage object';end if;
  q:=public.pintart_finance_accounting('list',jsonb_build_object('month',m));if not exists(select 1 from jsonb_array_elements(q->'rows') x where x->>'id'=fid::text) or (q->>'used_bytes')::int<123 then raise exception 'list missing';end if;
  q:=public.pintart_finance_accounting('prepare',jsonb_build_object('version',v,'format','package','month',m));eid:=(q->>'export_id')::uuid;
  if q->>'snapshot_hash' !~ '^[a-f0-9]{64}$' or q#>>'{payload,ledger,0,id}' is null or q->'payload' ? 'clients' or not exists(select 1 from jsonb_array_elements(q->'attachments') x where x->>'id'=fid::text) then raise exception 'package snapshot invalid';end if;
  q:=public.pintart_finance_accounting('finish',jsonb_build_object('export_id',eid,'outcome','generated','sha256',repeat('b',64),'size',1234));
  if q->>'action'<>'generated' or q#>>'{metadata,artifact_sha256}'<>repeat('b',64) then raise exception 'finish invalid';end if;
  r:=public.pintart_finance_accounting('finish',jsonb_build_object('export_id',eid,'outcome','failed'));if r->>'id'<>q->>'id' or r->>'action'<>'generated' then raise exception 'terminal overwritten';end if;
  q:=public.pintart_finance_accounting('prepare',jsonb_build_object('version',v,'format','ledger_csv','from',d,'to',d,'type','Saída','origin','other','method','Pix'));
  if jsonb_array_length(q#>'{payload,ledger}')<>1 or q#>>'{payload,ledger,0,id}'<>entry then raise exception 'mixed payment filter invalid';end if;
  q:=public.pintart_finance_accounting('prepare',jsonb_build_object('version',v,'format','print','month',m));r:=public.pintart_finance_accounting('finish',jsonb_build_object('export_id',q->>'export_id','outcome','print_requested'));
  if r->>'action'<>'print_requested' then raise exception 'print audit failed';end if;
  q:=public.pintart_finance_accounting('audit',jsonb_build_object('month',m));
  if (select count(*) from jsonb_array_elements(q->'rows') x where x->>'export_id'=eid::text)<>2 then raise exception 'missing audit pair';end if;
  -- A financial edit does not erase the historical attachment.
  execute 'reset role';q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('ledger',(select jsonb_agg(case when x->>'id'=entry then x||'{"desc":"Descrição corrigida"}'::jsonb else x end) from jsonb_array_elements(p->'ledger') x)),'remove','[]'::jsonb));v:=(q->>'version')::integer;
  execute 'set local role authenticated';q:=public.pintart_finance_accounting('get',jsonb_build_object('id',fid));
  if q->>'current_status'<>'alterado' or q#>>'{ledger_snapshot,desc}'<>'Comprovante fixture' then raise exception 'snapshot overwritten';end if;
  q:=public.pintart_finance_accounting('abandon',jsonb_build_object('id',fid,'reason','Envio de teste não realizado'));
  if q->>'status'<>'abandoned' or pintart_private.finance_evidence_access(key,true) or pintart_private.finance_evidence_access(key,false) then raise exception 'discard ACL';end if;
  q:=public.pintart_operational_backup();if (q->>'schemaVersion')::int not between 9 and 10 or not exists(select 1 from jsonb_array_elements(q#>'{records,finance_evidence}') x where x->>'id'=fid::text) or not exists(select 1 from jsonb_array_elements(q#>'{records,finance_export_events}') x where x->>'export_id'=eid::text) then raise exception 'backup inventory';end if;
  perform set_config('request.jwt.claims',jsonb_set(claims::jsonb,'{aal}','"aal1"')::text,true);
  denied:=false;begin perform public.pintart_finance_accounting('list',jsonb_build_object('month',m));exception when insufficient_privilege then denied:=true;end;if not denied then raise exception 'AAL1 accepted';end if;
  if pintart_private.finance_evidence_access(key,false) then raise exception 'AAL1 storage';end if;
  execute 'set local role anon';perform set_config('request.jwt.claims','{"role":"anon"}',true);
  denied:=false;begin perform public.pintart_finance_accounting('audit',jsonb_build_object('month',m));exception when insufficient_privilege then denied:=true;end;if not denied then raise exception 'anon accepted';end if;
  execute 'reset role';
  if has_table_privilege('authenticated','pintart_private.finance_evidence','SELECT') or has_table_privilege('authenticated','pintart_private.finance_export_events','UPDATE') or has_table_privilege('anon','pintart_private.finance_evidence','SELECT') then raise exception 'direct privileges';end if;
  raise exception 'rollback fixture' using errcode='P0004';
 exception when sqlstate 'P0004' then null;end;
 if (select version from pintart_private.state_head where id=1)<>orig or (select payload from public.pintart_state where id=1) is distinct from oldp or exists(select 1 from pintart_private.finance_evidence where id=fid) or exists(select 1 from pintart_private.finance_export_events where export_id=eid) or not pintart_core.snapshot_integrity() then raise exception 'rollback failed';end if;
end $test$;
select 'finance_evidence_audit_fixture_pass' as result;
