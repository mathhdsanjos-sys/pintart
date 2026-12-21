-- Synthetic receipt share/metadata fixture; no messages, real bookings or retained client records.
do $test$
declare v integer; p jsonb; aid uuid; sid uuid; admin_claim text; r uuid:=gen_random_uuid();
 c1 text:='share-fixture-one';c2 text:='share-fixture-two';svc text:='share-fixture-service';
 p1 text; p2 text; q jsonb; args jsonb; k text; k2 text; t1 text; t2 text;
begin
 select version,payload into strict v,p from public.pintart_state where id=1;
 select s.user_id,s.id into strict aid,sid from auth.sessions s join pintart_private.admins a on a.user_id=s.user_id where s.aal='aal2' order by s.updated_at desc limit 1;
 admin_claim:=jsonb_build_object('sub',aid,'role','authenticated','aal','aal2','session_id',sid,'amr',jsonb_build_array(jsonb_build_object('method','totp','timestamp',floor(extract(epoch from now())))))::text;
 select '+5547'||x::text into p1 from generate_series(900001000,900001100) x where not exists(select 1 from pintart_core.clients c where c.phone='+5547'||x::text) limit 1;
 select '+5548'||x::text into p2 from generate_series(900001000,900001100) x where not exists(select 1 from pintart_core.clients c where c.phone='+5548'||x::text) limit 1;
 begin
  execute 'reset role';
  perform set_config('request.jwt.claims',admin_claim,true);
  p:=p||jsonb_build_object('clients',(p->'clients')||jsonb_build_array(
    jsonb_build_object('id',c1,'name','Share Fixture One','birth','1990-01-02','phone',p1,'email','share-fixture-one@example.invalid','cashback',0,'noshow',0,'consent',true),
    jsonb_build_object('id',c2,'name','Share Fixture Two','birth','1990-01-02','phone',p2,'email','share-fixture-two@example.invalid','cashback',0,'noshow',0,'consent',true)),
   'services',(p->'services')||jsonb_build_array(jsonb_build_object('id',svc,'name','Share Fixture Service','price',100,'duration',60,'active',true)),
   'settings',(p->'settings')||'{"shop":true}'::jsonb,
   'mediaCategories',jsonb_build_object('gallery',jsonb_build_array('Referência Fixture'),'products',jsonb_build_array('Novidade Fixture')),
   'products',(p->'products')||jsonb_build_array(jsonb_build_object('id','share-fixture-product','name','Produto Fixture','cat','Novidade Fixture','desc','Teste','active',true,'image','','url','')));
  q:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));
  if q#>'{payload,mediaCategories}' is distinct from p->'mediaCategories' or pintart_core.reconstruct_state()->'mediaCategories' is distinct from p->'mediaCategories' then raise exception 'Category metadata missing';end if;
  args:=jsonb_build_object('id',r,'client_id',c1,'service_id',svc,'payment_date',current_date-1,'service_date',current_date-1,'amount','100.00','payment_method','Pix','issuer_name','Pintart Fixture','issuer_professional','Fixture','note','Fixture','confirmed',true);
  q:=public.pintart_receipts('issue',args);
  q:=public.pintart_receipt_share_create(r);k:=q->>'key';
  if coalesce(k,'')!~ '^[a-f0-9]{64}$' then raise exception 'Key missing';end if;
  if has_function_privilege('anon','public.pintart_receipt_share_create(uuid)','execute') then raise exception 'Anon can create share';end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',aid,'role','authenticated','aal','aal1','session_id',sid)::text,true);
  begin perform public.pintart_receipt_share_create(r);raise exception 'AAL1 can share';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims','{"role":"anon"}',true);
  execute 'set local role anon';
  t1:=public.pintart_phone_login(p1,'1990-01-02')->>'token';
  t2:=public.pintart_phone_login(p2,'1990-01-02')->>'token';
  if t1 is null or t2 is null then raise exception 'Fixture login failed';end if;
  q:=public.pintart_phone_portal(t1,'catalog','{}');
  if not exists(select 1 from jsonb_array_elements(q#>'{content,media}') x where x->>'title'='Produto Fixture' and x->>'category'='Novidade Fixture') then raise exception 'Public category missing';end if;
  q:=public.pintart_receipt_shared(k,t2);
  if q->>'unavailable'<>'true' then raise exception 'Other customer can read';end if;
  q:=public.pintart_receipt_shared(k,'bad-token');
  if q->>'session_expired'<>'true' then raise exception 'Anonymous access allowed';end if;
  q:=public.pintart_receipt_shared(k,t1);
  if q#>>'{receipt,client_name}'<>'Share Fixture One' or q#>'{receipt,issued_by}' is not null or q#>'{receipt,client_id}' is not null then raise exception 'Receipt projection invalid';end if;
  execute 'reset role';
  perform set_config('request.jwt.claims',admin_claim,true);
  k2:=public.pintart_receipt_share_create(r)->>'key';
  if k2=k or public.pintart_receipt_shared(k,t1)->>'unavailable'<>'true' then raise exception 'Old link remains active';end if;
  update pintart_private.receipt_share_keys set expires_at=now()-interval '1 minute' where receipt_id=r;
  if public.pintart_receipt_shared(k2,t1)->>'unavailable'<>'true' then raise exception 'Expired link accepted';end if;
  k2:=public.pintart_receipt_share_create(r)->>'key';
  perform public.pintart_receipts('void',jsonb_build_object('id',r,'reason','Synthetic fixture'));
  if public.pintart_receipt_shared(k2,t1)->>'unavailable'<>'true' then raise exception 'Cancelled receipt leak';end if;
  raise exception 'rollback fixture' using errcode='P0004';
 exception when sqlstate 'P0004' then null;end;
 if (select version from pintart_private.state_head where id=1)<>v or exists(select 1 from pintart_private.receipts where id=r) then raise exception 'Fixture not rolled back';end if;
end $test$;
select 'receipt_share_actual_anon_and_categories_pass' as result;
