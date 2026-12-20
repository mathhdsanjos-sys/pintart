-- Execute manualmente somente em projeto piloto sem clientes ou atendimentos.
-- Os registros de teste são revertidos; não use como migração de produção.
begin;
do $bench$
declare baseline jsonb; fixture jsonb; saved jsonb; result jsonb:='{}'; admin_uid uuid; v integer; t timestamptz; started timestamptz; load_ms numeric; save_ms numeric; edit_ms numeric; bytes integer; changed jsonb; sv text:='bench_stage11_service';
begin
  select version into strict v from pintart_private.state_head where id=1;
  baseline:=pintart_core.reconstruct_state();
  if jsonb_array_length(baseline->'appointments')<>0 or jsonb_array_length(baseline->'clients')<>0 then raise exception 'Benchmark requires empty pilot dataset';end if;
  select user_id into strict admin_uid from pintart_private.admins limit 1;
  fixture:=baseline||jsonb_build_object(
   'services',(baseline->'services')||jsonb_build_array(jsonb_build_object('id',sv,'name','Benchmark service','price',80,'duration',60,'active',true)),
   'clients',(select jsonb_agg(jsonb_build_object('id','bench_stage11_c'||i,'name','Benchmark '||i,'email','bench-stage11-'||i||'@example.invalid','cashback',0,'noshow',0,'consent',false) order by i) from generate_series(1,250)i),
   'appointments',(select jsonb_agg(jsonb_build_object('id','bench_stage11_a'||i,'client','bench_stage11_c'||(1+(i-1)%250),'service',sv,'date',(date '2025-01-01'+((i-1)/6))::text,'time',lpad((9+(i-1)%6)::text,2,'0')||':00','duration',60,'price',80,'status','Concluído','extras',0,'cost',10,'completedAt',(date '2025-01-01'+((i-1)/6))::text,'paymentMethod','Pix') order by i) from generate_series(1,500)i),
   'ledger',(select jsonb_agg(jsonb_build_object('id','bench_stage11_l'||i,'appointmentId','bench_stage11_a'||i,'date',(date '2025-01-01'+((i-1)/6))::text,'type','Entrada','amount',80,'status','Pago','method','Pix','desc','Benchmark') order by i) from generate_series(1,500)i));
  bytes:=octet_length(fixture::text);
  begin
   execute 'set local role authenticated';
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_uid,'role','authenticated','aal','aal2')::text,true);
   t:=clock_timestamp();saved:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',fixture,'remove','[]'::jsonb));save_ms:=round(extract(epoch from clock_timestamp()-t)*1000,2);
   if saved->'payload' is distinct from fixture then raise exception 'save parity';end if;
   t:=clock_timestamp();saved:=public.pintart_admin_state('load','{}');load_ms:=round(extract(epoch from clock_timestamp()-t)*1000,2);
   if saved->'payload' is distinct from fixture then raise exception 'load parity';end if;
   changed:=jsonb_set(fixture,'{clients,0,name}','"Benchmark edited"');
   t:=clock_timestamp();saved:=public.pintart_admin_state('save',jsonb_build_object('version',v+1,'patch',jsonb_build_object('clients',changed->'clients'),'remove','[]'::jsonb));edit_ms:=round(extract(epoch from clock_timestamp()-t)*1000,2);
   if saved->'payload' is distinct from changed then raise exception 'edit parity';end if;
   execute 'reset role';set constraints all immediate;
   if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from changed then raise exception 'relational parity';end if;
   result:=jsonb_build_object('clients',250,'appointments',500,'ledger',500,'bytes',bytes,'initial_save_ms',save_ms,'load_ms',load_ms,'client_edit_ms',edit_ms,'parity',true);
   raise exception 'rollback_stage11_benchmark' using errcode='P0002';
  exception when no_data_found then if sqlerrm<>'rollback_stage11_benchmark' then raise;end if;end;
  if (select version from pintart_private.state_head where id=1)<>v or pintart_core.reconstruct_state() is distinct from baseline then raise exception 'rollback parity';end if;
  perform set_config('pintart.benchmark_result',(result||jsonb_build_object('rollback',true))::text,true);
end $bench$;
select current_setting('pintart.benchmark_result')::jsonb as benchmark;
rollback;

