-- All fixture business data are rolled back. Use a current real Auth session ID
-- only to exercise the server guard; no tokens, passwords or session IDs are returned.
do $test$
declare orig jsonb; p jsonb; q jsonb; patch jsonb; bad jsonb; v int; basev int;
 admin_id uuid; sid uuid; now_s bigint:=floor(extract(epoch from now())); today date:=(now() at time zone 'America/Sao_Paulo')::date;
 supplier jsonb; item jsonb; quote jsonb; ledger jsonb; movement jsonb; claims jsonb;
begin
 select version,payload into strict basev,orig from public.pintart_state where id=1;
 select user_id into strict admin_id from pintart_private.admins limit 1;
 select id into strict sid from auth.sessions where user_id=admin_id order by created_at desc limit 1;
 supplier:='{"id":"stage16_f","name":"Fornecedor fictício","cat":"Materiais","active":true,"contact":"Fixture","phone":"","email":"","city":"","website":"","terms":"","notes":""}'::jsonb;
 item:='{"id":"stage16_i","name":"Insumo fictício","supplier":"stage16_f","pack":10,"measure":"g","cost":10,"sealed":2,"open":0,"usage":1,"min":1}'::jsonb;
 quote:=jsonb_build_object('id','stage16_q','supplier','stage16_f','product','stage16_i','date',today,'validUntil','','qty',2,'price',10,'freight',5,'packSize',10,'measure','g','note','Fixture');
 ledger:=jsonb_build_object('id','stage16_l','date',today,'type','Saída','desc','Compra fixture','cat','Estoque','amount',25,'status','Pago','method','Pix','purchaseId','stage16_p');
 movement:=jsonb_build_object('id','stage16_m','date',today,'product','stage16_i','type','Compra','qty',20,'note','Fixture','purchaseId','stage16_p','supplierId','stage16_f','packSize',10,'packageCount',2,'measure','g');
 claims:=jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2','session_id',sid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',now_s)));
 begin
  execute 'set local role authenticated';
  for bad in select value from jsonb_array_elements(jsonb_build_array(
   claims||'{"aal":"aal1"}',
   claims-'amr',
   claims||jsonb_build_object('amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',now_s-2592000))),
   claims||jsonb_build_object('amr',jsonb_build_array(jsonb_build_object('method','password','timestamp',now_s))),
   claims||jsonb_build_object('session_id',gen_random_uuid()),
   claims||jsonb_build_object('sub',gen_random_uuid())
  )) loop
   perform set_config('request.jwt.claims',bad::text,true);
   begin perform public.pintart_admin_state('load','{}');raise exception 'Acesso administrativo indevido';exception when insufficient_privilege then null;end;
  end loop;
  perform set_config('request.jwt.claims',claims::text,true);
  q:=public.pintart_admin_state('load','{}');if q->'payload' is distinct from orig then raise exception 'AAL2 recente deveria acessar';end if;
  patch:=jsonb_build_object('suppliers',(orig->'suppliers')||jsonb_build_array(supplier),'stock',(orig->'stock')||jsonb_build_array(item),'supplierQuotes',coalesce(orig->'supplierQuotes','[]'::jsonb)||jsonb_build_array(quote),'ledger',(orig->'ledger')||jsonb_build_array(ledger),'movements',(orig->'movements')||jsonb_build_array(movement));
  q:=public.pintart_admin_state('save',jsonb_build_object('version',basev,'patch',patch,'remove','[]'::jsonb));p:=q->'payload';v:=(q->>'version')::int;
  if p is distinct from (orig||patch) then raise exception 'Metadados do diretório não preservados';end if;
  set constraints all immediate;
  q:=public.pintart_admin_state('load','{}');if q->'payload' is distinct from p then raise exception 'Falha na reconstrução';end if;
  for bad in select value from jsonb_array_elements(jsonb_build_array(
   jsonb_build_object('supplierQuotes',(p->'supplierQuotes')||jsonb_build_array(quote||'{"id":"stage16_dup"}')),
   jsonb_build_object('supplierQuotes',jsonb_build_array(quote||'{"supplier":"missing"}')),
   jsonb_build_object('supplierQuotes',jsonb_build_array(quote||'{"qty":0}')),
   jsonb_build_object('supplierQuotes',jsonb_build_array(quote||'{"freight":-1}')),
   jsonb_build_object('movements',(p->'movements')||jsonb_build_array(movement||'{"id":"stage16_bad","packageCount":3}'))
  )) loop
   begin perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',bad,'remove','[]'::jsonb));raise exception 'Registro inválido aceito';exception when check_violation then null;end;
  end loop;
  raise exception using errcode='PT016',message='Fixture aprovada; rollback';
 exception when sqlstate 'PT016' then null;end;
 if (select version from pintart_private.state_head where id=1)<>basev or (select payload from public.pintart_state where id=1) is distinct from orig then raise exception 'Fixture não revertida';end if;
end $test$;
select 'stage16_fixture_passed' result;
