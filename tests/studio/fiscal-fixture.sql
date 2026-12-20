-- Validate live RPC, persistence, AAL and validation; all test records rolled back.
do $test$
declare p jsonb; q jsonb; original jsonb; valid_patch jsonb; bad jsonb; v integer; basev integer; admin_id uuid; fixture_session uuid; other uuid:=gen_random_uuid();
 today date:=(now() at time zone 'America/Sao_Paulo')::date;
 y text:=to_char(today,'YYYY'); m text:=to_char(today,'YYYY-MM');
begin
 select version,payload into strict basev,original from public.pintart_state where id=1;
 select user_id into strict admin_id from pintart_private.admins limit 1;
 select id into strict fixture_session from auth.sessions where user_id=admin_id order by created_at desc limit 1;
 valid_patch:=jsonb_build_object(
  'fiscalYears',jsonb_build_array(jsonb_build_object('id',y,'regime','MEI','startMonth',1,'limit',null)),
  'fiscalMonths',jsonb_build_array(jsonb_build_object('id',m,'gross',0,'source','Fixture fiscal','recordedAt',today)),
  'fiscalTasks',jsonb_build_array(jsonb_build_object('id','stage15_task','year',y,'title','Fixture DAS','competence',m,'due',today,'status','Pendente','amount',null,'completedAt','','receiptRef','','note','Fixture de conferência')),
  'fiscalInvoices','[]'::jsonb);
 begin
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',other,'role','authenticated','aal','aal2')::text,true);
  begin perform public.pintart_admin_state('load','{}');raise exception 'Cliente acessou fiscal';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal1')::text,true);
  begin perform public.pintart_admin_state('load','{}');raise exception 'AAL1 acessou fiscal';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2','session_id',fixture_session,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text,true);
  q:=public.pintart_admin_state('save',jsonb_build_object('version',basev,'patch',valid_patch,'remove','[]'::jsonb));
  p:=q->'payload';v:=(q->>'version')::int;
  if p is distinct from (original||valid_patch) or v<>basev+1 then raise exception 'Dados fiscais ou anteriores alterados';end if;
  q:=public.pintart_admin_state('load','{}');
  if q->'payload' is distinct from p then raise exception 'Falha de roundtrip fiscal';end if;
  for bad in select value from jsonb_array_elements(jsonb_build_array(
    jsonb_build_object('fiscalYears','{}'::jsonb),
    jsonb_build_object('fiscalYears',(p->'fiscalYears')||(p->'fiscalYears')),
    jsonb_build_object('fiscalYears',jsonb_build_array(jsonb_set(p#>'{fiscalYears,0}','{startMonth}','13'::jsonb))),
    jsonb_build_object('fiscalMonths',jsonb_build_array(jsonb_set(p#>'{fiscalMonths,0}','{gross}','-1'::jsonb))),
    jsonb_build_object('fiscalMonths',jsonb_build_array(jsonb_set(p#>'{fiscalMonths,0}','{gross}','0.001'::jsonb))),
    jsonb_build_object('fiscalMonths',jsonb_build_array(jsonb_set(p#>'{fiscalMonths,0}','{source}','""'::jsonb))),
    jsonb_build_object('fiscalTasks',jsonb_build_array(jsonb_set(p#>'{fiscalTasks,0}','{due}','"2026-02-30"'::jsonb))),
    jsonb_build_object('fiscalTasks',jsonb_build_array(jsonb_set(p#>'{fiscalTasks,0}','{status}','"Concluído"'::jsonb))),
    jsonb_build_object('fiscalInvoices',jsonb_build_array(jsonb_build_object('id','missing','status','Emitida externamente','reference','123','note','','recordedAt',today)))
  )) loop
    begin
      perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',bad,'remove','[]'::jsonb));
      raise exception 'Registro inválido aceito: %',bad;
    exception when check_violation then null;end;
  end loop;
  q:=public.pintart_admin_state('load','{}');
  if q->'payload' is distinct from p or (q->>'version')::int<>v then raise exception 'Gravação inválida alterou o banco';end if;
  raise exception using errcode='PT015',message='Fixture fiscal aprovada; rollback';
 exception when sqlstate 'PT015' then null;end;
 if (select version from pintart_private.state_head where id=1)<>basev
  or (select payload from public.pintart_state where id=1) is distinct from original
 then raise exception 'Fixture não foi revertida';end if;
 raise notice 'Fixture fiscal aprovada, dados originais preservados';
end $test$;
