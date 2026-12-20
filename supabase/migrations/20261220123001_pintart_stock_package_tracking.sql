-- Individual package tracking: existing aggregate stock and legacy history stay valid.
lock table pintart_private.state_head in share row exclusive mode;
create table pintart_core.stock_packages(
 id text primary key, ordinal integer not null check(ordinal>0),
 product_id text not null references pintart_core.stock_items(id) deferrable initially deferred,
 lot text not null check(length(lot)<=100), expires_on date,
 supplier_id text references pintart_core.suppliers(id) deferrable initially deferred,
 acquired_on date not null, purchase_id text references pintart_core.stock_movements(purchase_id) deferrable initially deferred,
 pack_size numeric not null check(pack_size>0), pack_cost numeric not null check(pack_cost>=0),
 initial_qty numeric not null check(initial_qty>0 and initial_qty<=pack_size),
 initial_status text not null check(initial_status in ('sealed','open')),
 remaining numeric not null check(remaining>=0 and remaining<=initial_qty),
 status text not null check(status in ('sealed','open','empty','discarded')),
 unique(ordinal) deferrable initially deferred,
 check(expires_on is null or expires_on>=acquired_on),
 check((initial_status='sealed' and initial_qty=pack_size) or initial_status='open'),
 check((status='sealed' and remaining=pack_size) or (status='open' and remaining>0) or (status in ('empty','discarded') and remaining=0))
);
create index stock_packages_product_idx on pintart_core.stock_packages(product_id);
create index stock_packages_purchase_idx on pintart_core.stock_packages(purchase_id);
create index stock_packages_supplier_idx on pintart_core.stock_packages(supplier_id);
create index stock_packages_expiry_idx on pintart_core.stock_packages(expires_on) where status in ('sealed','open');
create table pintart_core.stock_package_links(
 movement_id text primary key references pintart_core.stock_movements(id) deferrable initially deferred,
 package_id text not null references pintart_core.stock_packages(id) deferrable initially deferred
);
create index stock_package_links_package_idx on pintart_core.stock_package_links(package_id);
alter table pintart_core.stock_packages enable row level security;
alter table pintart_core.stock_package_links enable row level security;
revoke all on pintart_core.stock_packages,pintart_core.stock_package_links from public,anon,authenticated,service_role;

create function pintart_private.validate_stock_packages(p jsonb, prior jsonb) returns void
language plpgsql set search_path='' as $$
declare rows jsonb:=coalesce(p->'stockPackages','[]'::jsonb); old_rows jsonb:=coalesce(prior->'stockPackages','[]'::jsonb);
 current_stock jsonb; old_stock jsonb; current_packages jsonb; old_packages jsonb; old_movements jsonb; appointments jsonb; purchases jsonb; purchase_ledger jsonb; by_package jsonb;
 b jsonb; prev jsonb; item jsonb; old_item jsonb; m jsonb; a jsonb; purch jsonb; cashrow jsonb;
 stat text; rem numeric; count_sealed integer; count_open integer; open_qty numeric; initial_sealed integer; initial_open numeric;
 amount numeric; cost_sum numeric; qty_sum numeric; movement_date date;
 local_today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 if jsonb_typeof(rows) is distinct from 'array' or jsonb_typeof(old_rows) is distinct from 'array'
    or (prior ? 'stockPackages' and not p ? 'stockPackages') then raise exception 'Coleção de embalagens inválida' using errcode='23514';end if;
 if exists(select 1 from jsonb_array_elements(rows) x where jsonb_typeof(x) is distinct from 'object' or jsonb_typeof(x->'id') is distinct from 'string'
  or (x->>'id') !~ '^[a-zA-Z0-9_-]{1,128}$' or not (x ?& array['id','product','lot','expiry','supplier','acquiredOn','purchaseId','pack','cost','initialQty','initialStatus','remaining','status'])
  or x-array['id','product','lot','expiry','supplier','acquiredOn','purchaseId','pack','cost','initialQty','initialStatus','remaining','status']<>'{}'::jsonb)
  or exists(select 1 from jsonb_array_elements(rows) x group by x->>'id' having count(*)>1)
 then raise exception 'Registro de embalagem inválido ou duplicado' using errcode='23514';end if;
 current_stock:=pintart_private.record_lookup(p->'stock','id');
 old_stock:=pintart_private.record_lookup(prior->'stock','id');
 current_packages:=pintart_private.record_lookup(rows,'id');old_packages:=pintart_private.record_lookup(old_rows,'id');
 old_movements:=pintart_private.record_lookup(prior->'movements','id');
 appointments:=pintart_private.record_lookup(p->'appointments','id');
 purchases:=pintart_private.record_lookup(p->'movements','purchaseId');
 purchase_ledger:=pintart_private.record_lookup(p->'ledger','purchaseId');
 select coalesce(jsonb_object_agg(k,events),'{}'::jsonb) into by_package from (
  select x->>'packageId' k,jsonb_agg(x order by n) events from jsonb_array_elements(p->'movements') with ordinality as a(x,n)
  where x->>'packageId' is not null group by x->>'packageId') t;
 -- Existing physical packages and their acquisition fields are immutable.
 for prev in select value from jsonb_array_elements(old_rows) loop
  b:=current_packages->(prev->>'id');
  if b is null or (b-array['remaining','status']) is distinct from (prev-array['remaining','status'])
  then raise exception 'Histórico de embalagem é imutável' using errcode='23514';end if;
 end loop;
 for old_item in select value from jsonb_array_elements(prior->'stock') where value->'trackPackages'='true'::jsonb loop
  item:=current_stock->(old_item->>'id');
  if (item->'trackPackages') is distinct from 'true'::jsonb then raise exception 'Controle por embalagem não pode ser desativado' using errcode='23514';end if;
  if (item->'pack' is distinct from old_item->'pack' or item->'measure' is distinct from old_item->'measure')
    and exists(select 1 from jsonb_array_elements(old_rows) x where x->>'product'=old_item->>'id') then raise exception 'Unidade e conteúdo com histórico de embalagem são imutáveis' using errcode='23514';end if;
 end loop;
 for b in select value from jsonb_array_elements(rows) loop
  item:=current_stock->(b->>'product');old_item:=old_stock->(b->>'product');prev:=old_packages->(b->>'id');
  if item is null or item->'trackPackages' is distinct from 'true'::jsonb or jsonb_typeof(b->'product') is distinct from 'string'
    or jsonb_typeof(b->'lot') is distinct from 'string' or length(b->>'lot')>100
    or jsonb_typeof(b->'expiry') not in ('null','string') or jsonb_typeof(b->'supplier') not in ('null','string')
    or jsonb_typeof(b->'purchaseId') not in ('null','string')
    or not pintart_private.valid_date(b->>'acquiredOn') or (b->>'acquiredOn')::date>local_today
    or (b->>'expiry' is not null and (not pintart_private.valid_date(b->>'expiry') or (b->>'expiry')::date<(b->>'acquiredOn')::date))
    or jsonb_typeof(b->'pack') is distinct from 'number' or jsonb_typeof(b->'cost') is distinct from 'number'
    or jsonb_typeof(b->'initialQty') is distinct from 'number' or jsonb_typeof(b->'remaining') is distinct from 'number'
    or (b->>'pack')::numeric<=0 or (b->>'pack')::numeric<>(item->>'pack')::numeric or (b->>'cost')::numeric<0
    or (b->>'initialQty')::numeric<=0 or (b->>'initialQty')::numeric>(b->>'pack')::numeric
    or coalesce(b->>'initialStatus','') not in ('sealed','open')
    or (b->>'initialStatus'='sealed' and b->'initialQty'<>b->'pack')
  then raise exception 'Dados de embalagem inválidos' using errcode='23514';end if;
  if prev is null then
   if b->>'purchaseId' is null then
    if old_item->'trackPackages'='true'::jsonb or b->>'lot'<>'' or b->>'expiry' is not null or (b->>'acquiredOn')::date<>local_today
      then raise exception 'Saldo inicial só pode ser criado na ativação, sem inventar lote ou validade' using errcode='23514';end if;
   else
    purch:=purchases->(b->>'purchaseId');
    if purch is null or old_movements ? (purch->>'id') or purch->>'type'<>'Compra' or purch->>'product'<>b->>'product'
     or purch->>'date'<>b->>'acquiredOn' or b->>'initialStatus'<>'sealed' then raise exception 'Embalagem nova exige compra vinculada' using errcode='23514';end if;
   end if;
  end if;
  stat:=b->>'initialStatus';rem:=(b->>'initialQty')::numeric;
  for m in select value from jsonb_array_elements(coalesce(by_package->(b->>'id'),'[]'::jsonb)) loop
   movement_date:=(m->>'date')::date; amount:=(m->>'qty')::numeric;
   if m->>'product'<>b->>'product' or movement_date<(b->>'acquiredOn')::date
    or (not (old_movements ? (m->>'id')) and movement_date<>local_today)
    or m ? 'purchaseId' then raise exception 'Movimento de embalagem inválido' using errcode='23514';end if;
   if m ? 'appointmentId' then
    a:=appointments->(m->>'appointmentId');
    if a is null or a->>'status'<>'Concluído' or a->>'completedAt'<>m->>'date' then raise exception 'Movimento sem conclusão vinculada' using errcode='23514';end if;
   end if;
   if m->>'type'='Abertura' then
    if stat<>'sealed' or amount<>(b->>'pack')::numeric or (b->>'expiry' is not null and movement_date>(b->>'expiry')::date)
     then raise exception 'Abertura inválida ou embalagem vencida' using errcode='23514';end if;
    stat:='open';
   elsif m->>'type'='Baixa' then
    if stat<>'open' or amount<=0 or amount>rem or not (m ? 'appointmentId') or (b->>'expiry' is not null and movement_date>(b->>'expiry')::date)
      then raise exception 'Consumo inválido, excedente ou vencido' using errcode='23514';end if;
    rem:=rem-amount;if rem=0 then stat:='empty';end if;
   elsif m->>'type'='Ajuste' then
    if stat not in ('sealed','open') or amount<>-rem or m ? 'appointmentId' or coalesce(m->>'note','') !~ '^Descarte: .+'
      then raise exception 'Descarte inválido' using errcode='23514';end if;
    rem:=0;stat:='discarded';
   else raise exception 'Movimento não permitido para embalagem' using errcode='23514';end if;
  end loop;
  if b->>'status' is distinct from stat or (b->>'remaining')::numeric is distinct from rem then raise exception 'Saldo ou status de embalagem não corresponde ao histórico' using errcode='23514';end if;
 end loop;
 -- Each recent tracked movement must point to a real package (except purchases).
 for m in select value from jsonb_array_elements(p->'movements') loop
  item:=current_stock->(m->>'product');
  if m ? 'packageId' and (jsonb_typeof(m->'packageId') is distinct from 'string' or not coalesce(current_packages ? (m->>'packageId'),false)) then raise exception 'Movimento aponta embalagem inexistente' using errcode='23514';end if;
  if item->'trackPackages' is distinct from 'true'::jsonb or old_movements ? (m->>'id') then continue;end if;
  if m->>'type'='Compra' then
   cashrow:=purchase_ledger->(m->>'purchaseId');
   select coalesce(sum((x->>'initialQty')::numeric),0),coalesce(sum((x->>'cost')::numeric),0) into qty_sum,cost_sum
    from jsonb_array_elements(rows) x where x->>'purchaseId'=m->>'purchaseId' and x->>'product'=m->>'product';
   if cashrow is null or qty_sum<>(m->>'qty')::numeric or abs(cost_sum-(cashrow->>'amount')::numeric)>.001
    then raise exception 'Compra não corresponde às embalagens e ao pagamento' using errcode='23514';end if;
  elsif not (m ? 'packageId') then raise exception 'Movimento rastreável exige embalagem identificada' using errcode='23514';end if;
 end loop;
 -- The existing aggregate representation is always equal to the physical balances.
 for item in select value from jsonb_array_elements(p->'stock') where value->'trackPackages'='true'::jsonb loop
  old_item:=old_stock->(item->>'id');
  select count(*) filter(where x->>'status'='sealed'),count(*) filter(where x->>'status'='open'),
   coalesce(sum((x->>'remaining')::numeric) filter(where x->>'status'='open'),0),
   count(*) filter(where x->>'purchaseId' is null and x->>'initialStatus'='sealed'),
   coalesce(sum((x->>'initialQty')::numeric) filter(where x->>'purchaseId' is null and x->>'initialStatus'='open'),0)
  into count_sealed,count_open,open_qty,initial_sealed,initial_open
  from jsonb_array_elements(rows) x where x->>'product'=item->>'id';
  if count_open>1 or count_sealed<>(item->>'sealed')::integer or open_qty<>(item->>'open')::numeric then raise exception 'Saldo agregado não corresponde às embalagens' using errcode='23514';end if;
  if old_item is not null and old_item->'trackPackages' is distinct from 'true'::jsonb and
    (initial_sealed<>(old_item->>'sealed')::integer or initial_open<>(old_item->>'open')::numeric)
    then raise exception 'Ativação deve preservar o saldo anterior' using errcode='23514';end if;
 end loop;
 -- Package cost cannot exceed the full recorded service cost (which may also include kits).
 if exists(select 1 from (
   select mv->>'appointmentId' aid,round(sum((mv->>'qty')::numeric*(pk->>'cost')::numeric/(pk->>'pack')::numeric),2) material_cost
   from jsonb_array_elements(p->'movements') mv join jsonb_array_elements(rows) pk on pk->>'id'=mv->>'packageId'
   where mv->>'type'='Baixa' group by mv->>'appointmentId') c
   where c.material_cost>coalesce((appointments->c.aid->>'cost')::numeric,0)+.01)
 then raise exception 'Custo registrado não cobre consumo rastreado' using errcode='23514';end if;
end $$;
revoke all on function pintart_private.validate_stock_packages(jsonb,jsonb) from public,anon,authenticated,service_role;

create function pintart_core.sync_stock_packages(p jsonb) returns void
language plpgsql set search_path='' as $$
begin
 insert into pintart_core.stock_packages as d(id,ordinal,product_id,lot,expires_on,supplier_id,acquired_on,purchase_id,pack_size,pack_cost,initial_qty,initial_status,remaining,status)
 select x->>'id',n::integer,x->>'product',x->>'lot',(x->>'expiry')::date,x->>'supplier',(x->>'acquiredOn')::date,x->>'purchaseId',(x->>'pack')::numeric,(x->>'cost')::numeric,(x->>'initialQty')::numeric,x->>'initialStatus',(x->>'remaining')::numeric,x->>'status'
 from jsonb_array_elements(coalesce(p->'stockPackages','[]'::jsonb)) with ordinality as t(x,n)
 on conflict(id) do update set ordinal=excluded.ordinal,remaining=excluded.remaining,status=excluded.status
 where (d.ordinal,d.remaining,d.status) is distinct from (excluded.ordinal,excluded.remaining,excluded.status);
 insert into pintart_core.stock_package_links(movement_id,package_id)
 select x->>'id',x->>'packageId' from jsonb_array_elements(p->'movements') x where x ? 'packageId'
 on conflict(movement_id) do nothing;
end $$;
revoke all on function pintart_core.sync_stock_packages(jsonb) from public,anon,authenticated,service_role;

create function pintart_core.sync_document_metadata_base(p jsonb) returns void
language plpgsql set search_path='' as $$
declare core text[]:=array['clients','suppliers','stock','services','revisions','appointments','movements','ledger'];
 flexible text[]:=array['kits','wait','rules','notices','gallery','products','courses','exam']; k text;
begin
 foreach k in array core loop
   delete from pintart_core.record_shape m where m.collection=k and not exists(select 1 from jsonb_array_elements(p->k) j where j->>'id'=m.row_id);
   insert into pintart_core.record_shape as m(collection,row_id,ordinal,extras,representation,absent)
   select k,j->>'id',n::integer,j-array(select key from jsonb_object_keys(t.typed) key),
     coalesce((select jsonb_object_agg(e.key,j->e.key) from jsonb_each(t.typed) e where j ? e.key and j->e.key is distinct from e.value),'{}'::jsonb),
     array(select key from jsonb_object_keys(t.typed) key where not j ? key order by key)
   from jsonb_array_elements(p->k) with ordinality as items(j,n)
   join pintart_core.typed_records t on t.collection=k and t.row_id=j->>'id'
   on conflict(collection,row_id) do update set ordinal=excluded.ordinal,extras=excluded.extras,representation=excluded.representation,absent=excluded.absent
   where (m.ordinal,m.extras,m.representation,m.absent) is distinct from (excluded.ordinal,excluded.extras,excluded.representation,excluded.absent);
 end loop;
 foreach k in array flexible loop
   delete from pintart_core.flex_records m where m.collection=k and not exists(select 1 from jsonb_array_elements(p->k) j where j->>'id'=m.row_id);
   insert into pintart_core.flex_records as m(collection,row_id,ordinal,attributes)
   select k,j->>'id',n::integer,j-'id' from jsonb_array_elements(p->k) with ordinality as items(j,n)
   on conflict(collection,row_id) do update set ordinal=excluded.ordinal,attributes=excluded.attributes
   where (m.ordinal,m.attributes) is distinct from (excluded.ordinal,excluded.attributes);
 end loop;
 foreach k in array array['root','settings','shopping'] loop
   delete from pintart_core.document_properties d where d.section=k
     and not (case when k='root' then p-(core||flexible||array['settings','shopping']) else p->k end) ? d.property;
   insert into pintart_core.document_properties as d(section,property,value)
   select k,e.key,e.value from jsonb_each(case when k='root' then p-(core||flexible||array['settings','shopping']) else p->k end) e
   on conflict(section,property) do update set value=excluded.value where d.value is distinct from excluded.value;
 end loop;
end $$;
create function pintart_core.reconstruct_state_base() returns jsonb
language sql stable set search_path='' as $$
 with all_records as (
   select m.collection,m.ordinal,((t.typed-m.absent)||m.representation||m.extras) record
    from pintart_core.record_shape m join pintart_core.typed_records t using(collection,row_id)
   union all
   select m.collection,m.ordinal,m.attributes||jsonb_build_object('id',m.row_id) from pintart_core.flex_records m
 ), collections as (
   select k,coalesce((select jsonb_agg(record order by ordinal) from all_records where collection=k),'[]'::jsonb) records
   from unnest(array['clients','suppliers','stock','services','revisions','appointments','movements','ledger','kits','wait','rules','notices','gallery','products','courses','exam']) k
 )
 select coalesce((select jsonb_object_agg(property,value) from pintart_core.document_properties where section='root'),'{}'::jsonb)
   ||(select jsonb_object_agg(k,records) from collections)
   ||jsonb_build_object(
      'settings',coalesce((select jsonb_object_agg(property,value) from pintart_core.document_properties where section='settings'),'{}'::jsonb),
      'shopping',coalesce((select jsonb_object_agg(property,value) from pintart_core.document_properties where section='shopping'),'{}'::jsonb))
$$;

revoke all on function pintart_core.sync_document_metadata_base(jsonb),pintart_core.reconstruct_state_base() from public,anon,authenticated,service_role;
-- Only an empty marker is kept in root metadata. The physical records live
-- in the relational package tables and reconstruct exactly in original order.
create or replace function pintart_core.sync_document_metadata(p jsonb) returns void
language plpgsql set search_path='' as $$
begin
 perform pintart_core.sync_stock_packages(p);
 if p ? 'stockPackages' then
  perform pintart_core.sync_document_metadata_base(jsonb_set(p,'{stockPackages}','[]'::jsonb));
 else perform pintart_core.sync_document_metadata_base(p);end if;
end $$;
create or replace function pintart_core.reconstruct_state() returns jsonb
language sql stable set search_path='' as $$
 with base as (select pintart_core.reconstruct_state_base() p)
 select case when p ? 'stockPackages' then jsonb_set(p,'{stockPackages}',(
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'product',product_id,'lot',lot,'expiry',expires_on,'supplier',supplier_id,
  'acquiredOn',acquired_on,'purchaseId',purchase_id,'pack',pack_size,'cost',pack_cost,'initialQty',initial_qty,
  'initialStatus',initial_status,'remaining',remaining,'status',status) order by ordinal),'[]'::jsonb)
  from pintart_core.stock_packages
 )) else p end from base
$$;

create or replace function pintart_core.snapshot_integrity() returns boolean
language sql stable set search_path='' as $$
 select not exists(select 1 from pintart_core.typed_records t full join pintart_core.record_shape m using(collection,row_id)
   where t.row_id is null or m.row_id is null)
 and not exists(
   select 1 from (select row_id,extras->>'packageId' as package_id from pintart_core.record_shape where collection='movements' and extras ? 'packageId') m
   full join pintart_core.stock_package_links l on l.movement_id=m.row_id
   where l.movement_id is null or m.row_id is null or l.package_id is distinct from m.package_id
 )
$$;
create or replace function pintart_private.write_relational_state() returns trigger
language plpgsql security definer set search_path='' as $$
declare hv integer; prior jsonb;
begin
 if (select auth.uid()) is null or not (select pintart_private.is_admin()) then raise exception 'Acesso negado' using errcode='42501';end if;
 select version into strict hv from pintart_private.state_head where id=1 for update;
 prior:=pintart_core.reconstruct_state();
 if new.id is distinct from old.id or new.version is distinct from old.version+1 or hv<>old.version or prior is distinct from old.payload
 then raise exception 'Versão inválida. Recarregue os dados.' using errcode='40001';end if;
 if jsonb_typeof(new.payload) is distinct from 'object' or octet_length(new.payload::text)>4000000
 then raise exception 'Documento inválido.' using errcode='23514';end if;
 if not pintart_core.snapshot_integrity() or (select source_version from pintart_core.sync_cursor where id=1) is distinct from hv
 then raise exception 'Dados relacionais inconsistentes.' using errcode='23514';end if;
 perform pintart_private.validate_payload(new.payload,prior);
 perform pintart_private.validate_stock_packages(new.payload,prior);
 perform pintart_private.validate_signal_transition(new.payload,prior);
 perform pintart_private.validate_cashback_transition(new.payload,prior);
 insert into pintart_private.state_backup(id,version,payload,original_updated_at,original_updated_by,captured_at)
   values(old.id,old.version,prior,old.updated_at,old.updated_by,now())
   on conflict (id) do update set version=excluded.version,payload=excluded.payload,
     original_updated_at=excluded.original_updated_at,original_updated_by=excluded.original_updated_by,captured_at=excluded.captured_at;
 perform pintart_core.sync_state(new.payload,new.version);
 perform pintart_core.sync_pix_document(new.payload);
 perform pintart_core.sync_document_metadata(new.payload);
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from new.payload
 then raise exception 'Falha de integridade relacional.' using errcode='23514';end if;
 new.updated_at:=now();new.updated_by:=(select auth.uid());
 update pintart_private.state_head set version=new.version,updated_at=new.updated_at,updated_by=new.updated_by where id=1;
 insert into pintart_private.audit(version,actor) values(new.version,new.updated_by);
 return new;
end $$;
do $test$
declare prior jsonb; fixture jsonb; res jsonb; v integer; uid uuid; other uuid:=gen_random_uuid();
begin
 select payload,version into strict prior,v from public.pintart_state where id=1;
 select user_id into strict uid from pintart_private.admins limit 1;
 begin
  fixture:=prior||jsonb_build_object(
    'clients',(prior->'clients')||'[{"id":"shape_fixture_c","name":"Cliente fictícia","email":"shape@example.invalid","phone":"","cashback":0,"noshow":0,"consent":false,"birth":"","custom":{"a":80},"extraNull":null}]'::jsonb,
    'suppliers',(prior->'suppliers')||'[{"id":"shape_fixture_f","name":"Fornecedor","phone":null,"historical":true}]'::jsonb,
    'stock',(prior->'stock')||'[{"id":"shape_fixture_i","name":"Insumo","pack":10,"cost":20,"sealed":2,"open":0,"usage":1,"min":1,"supplier":"shape_fixture_f"}]'::jsonb,
    'services',(prior->'services')||'[{"id":"shape_fixture_s","name":"Teste","price":50,"duration":60,"active":true,"recipe":"shape_fixture_i:1","metadata":{"x":2}}]'::jsonb,
    'revisions',(prior->'revisions')||'[{"id":"shape_fixture_r","service":"shape_fixture_s","date":"2098-01-01","price":50}]'::jsonb,
    'appointments',(prior->'appointments')||'[{"id":"shape_fixture_a","client":"shape_fixture_c","service":"shape_fixture_s","date":"2098-01-01","time":"09:00","duration":60,"price":50,"status":"Confirmado","extras":0,"notes":"Preservar"}]'::jsonb,
    'movements',(prior->'movements')||'[{"id":"shape_fixture_m","date":"2098-01-01","product":"shape_fixture_i","type":"Ajuste","qty":1,"note":"Preservar"}]'::jsonb,
    'ledger',(prior->'ledger')||'[{"id":"shape_fixture_l","date":"2098-01-01","type":"Saída","amount":12.34,"status":"Pago","method":"Pix","desc":"Preservar"}]'::jsonb,
    'wait',(prior->'wait')||'[{"id":"shape_fixture_w","name":"Fictícia","ordered":[null,1,2]}]'::jsonb,
    'settings',(prior->'settings')||'{"shapeTest":{"value":null,"array":[1,2]}}'::jsonb,
    'shopping',(prior->'shopping')||'{"shape_fixture_i":"Pendente"}'::jsonb,
    'newRoot',jsonb_build_object('any',null));
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',other,'role','authenticated','aal','aal2')::text,true);
  begin perform public.pintart_admin_state('load','{}');raise exception 'Fixture: unauthorized read';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role','authenticated','aal','aal1')::text,true);
  begin perform public.pintart_admin_state('load','{}');raise exception 'Fixture: AAL1 read';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role','authenticated','aal','aal2')::text,true);
  res:=public.pintart_admin_state('load','{}');
  if res->'payload' is distinct from prior then raise exception 'Fixture: load changed existing data';end if;
  res:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',fixture,'remove','[]'::jsonb));
  if res->'payload' is distinct from fixture or (res->>'version')::integer<>v+1 then raise exception 'Fixture: save response mismatch';end if;
  res:=public.pintart_admin_state('load','{}');
  if res->'payload' is distinct from fixture then raise exception 'Fixture: loss of shape or order';end if;
  begin
    perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch','{}'::jsonb,'remove','[]'::jsonb));
    raise exception 'Fixture: stale version accepted';
  exception when serialization_failure then null;end;
  res:=public.pintart_admin_state('save',jsonb_build_object('version',v+1,'patch',jsonb_build_object('settings',(fixture->'settings')||'{"shapeTest":false}'::jsonb),'remove','["newRoot"]'::jsonb));
  if res->'payload' is distinct from ((fixture||jsonb_build_object('settings',(fixture->'settings')||'{"shapeTest":false}'::jsonb))-'newRoot') then raise exception 'Fixture: patch/remove changed unrelated data';end if;
  execute 'reset role';
  set constraints all immediate;
  if not pintart_core.snapshot_integrity() or (select count(*) from pintart_core.record_shape where row_id like 'shape_fixture_%')<>8
    or not exists(select 1 from pintart_core.flex_records where row_id='shape_fixture_w') then raise exception 'Fixture: collection projection missing';end if;
  raise exception 'rollback_shape_fixture' using errcode='P0002';
 exception when no_data_found then if sqlerrm<>'rollback_shape_fixture' then raise;end if;end;
 if (select version from public.pintart_state where id=1)<>v or pintart_core.reconstruct_state() is distinct from prior then raise exception 'Fixture not rolled back';end if;
end $test$;
do $test$
declare pintart_test_result jsonb; p jsonb; draft jsonb; v integer; admin_id uuid; c1 uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid();
 d date:=(now() at time zone 'America/Sao_Paulo')::date+1; req jsonb; result jsonb; aid text; ch jsonb;
 original jsonb; refund jsonb; basev integer;
begin
  select payload,version into strict p,basev from public.pintart_state where id=1;
  select user_id into strict admin_id from pintart_private.admins limit 1;
  begin
    insert into auth.users(id,email,email_confirmed_at,role,aud) values
      (c1,'pintart-stage8-a@example.invalid',now(),'authenticated','authenticated'),
      (c2,'pintart-stage8-b@example.invalid',now(),'authenticated','authenticated');
    p:=p||jsonb_build_object('clients',(p->'clients')||jsonb_build_array(
      jsonb_build_object('id','stage8_fixture_clienta','name','Fixture A','email','pintart-stage8-a@example.invalid','cashback',0,'noshow',3,'consent',false),
      jsonb_build_object('id','stage8_fixture_clientb','name','Fixture B','email','pintart-stage8-b@example.invalid','cashback',0,'noshow',0,'consent',false)),
      'services',(p->'services')||'[{"id":"stage8_fixture_service","name":"Fixture","price":100,"duration":60,"active":true}]'::jsonb,
      'settings',(p->'settings')||'{"publicOpen":true,"days":"domingo, segunda, terça, quarta, quinta, sexta e sábado","months":3,"start":"09:00","end":"18:00","portalPix":true,"signal":25,"maxNoShow":3,"noShowAction":"Exigir sinal","pix":"fixture@example.invalid","pixName":"Fixture","pixCity":"Cidade"}'::jsonb);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    perform public.pintart_admin_state('save',jsonb_build_object('version',basev,'patch',p,'remove','[]'::jsonb));
    set constraints all immediate;
    execute 'set local role authenticated';
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
    req:=public.pintart_portal('request',jsonb_build_object('service_id','stage8_fixture_service','date',d,'time','09:00','price',100,'duration',60));
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    result:=public.pintart_portal('admin_decide',jsonb_build_object('id',req->>'id','decision','approve','version',basev+1));
    if result->>'awaiting_signal'<>'true' then raise exception 'Fixture: missing required deposit'; end if;
    aid:=result->>'appointment_id';
    pintart_test_result:=public.pintart_admin_state('load','{}');p:=pintart_test_result->'payload';v:=(pintart_test_result->>'version')::integer;
    if not exists(select 1 from jsonb_array_elements(p->'appointments') x where x->>'id'=aid and x->>'status'='Pendente' and (x->>'portalSignalRequired')::numeric=25)
      then raise exception 'Fixture: signal reservation not pending'; end if;
    draft:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'=aid then x||'{"status":"Confirmado"}'::jsonb else x end) from jsonb_array_elements(p->'appointments') x));
    begin
      perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',draft,'remove','[]'::jsonb));
      raise exception 'Fixture: confirmed without signal';
    exception when check_violation then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
    begin
      perform public.pintart_portal('pix_details',jsonb_build_object('appointment_id',aid));
      raise exception 'Fixture: another client fetched payment details';
    exception when invalid_parameter_value then null; end;
    begin
      perform public.pintart_portal('change_request',jsonb_build_object('appointment_id',aid,'kind','cancel'));
      raise exception 'Fixture: another client requested cancel';
    exception when invalid_parameter_value then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
    result:=public.pintart_portal('pix_details',jsonb_build_object('appointment_id',aid));
    if (result->>'amount')::numeric<>25 or result->>'pixKey'<>'fixture@example.invalid' then raise exception 'Fixture: wrong amount'; end if;
    if (public.pintart_portal('mine','{}')->'appointments'->0->>'signal_received')::numeric<>0 then raise exception 'Fixture: Pix quote recorded cash'; end if;
    -- Bank verified advance, followed by admin confirmation.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    original:=jsonb_build_object('id','stage8_fixture_advance','date',(now() at time zone 'America/Sao_Paulo')::date,'type','Entrada','status','Pago','method','Pix','amount',25,'pixAdvanceFor',aid,'pixBankRef','STAGE8FIXTURECREDIT');
    p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(original));
    perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb)); v:=v+1;
    p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'=aid then x||'{"status":"Confirmado"}'::jsonb else x end) from jsonb_array_elements(p->'appointments') x));
    perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb)); v:=v+1;
    -- Arbitrary direct date edit remains forbidden.
    draft:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'=aid then x||'{"time":"09:30"}'::jsonb else x end) from jsonb_array_elements(p->'appointments') x));
    begin
      perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',draft,'remove','[]'::jsonb));
      raise exception 'Fixture: unaudited date edit accepted';
    exception when check_violation then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
    result:=public.pintart_portal('change_slots',jsonb_build_object('appointment_id',aid,'date',d));
    if not (result->'slots' ? '09:30') or (result->'slots' ? '09:00') then raise exception 'Fixture: incorrect change slots'; end if;
    ch:=public.pintart_portal('change_request',jsonb_build_object('appointment_id',aid,'kind','reschedule','date',d,'time','09:30'));
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
    if jsonb_array_length(public.pintart_portal('mine','{}')->'changes')<>0 then raise exception 'Fixture: another client sees changes'; end if;
    begin
      perform public.pintart_portal('withdraw_change',jsonb_build_object('id',ch->>'id'));
      raise exception 'Fixture: other client withdrew request';
    exception when invalid_parameter_value then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal1')::text,true);
    begin
      perform public.pintart_portal('admin_decide',jsonb_build_object('id',ch->>'id','decision','approve','version',v));
      raise exception 'Fixture: AAL1 approved change';
    exception when insufficient_privilege then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    result:=public.pintart_portal('admin_decide',jsonb_build_object('id',ch->>'id','decision','approve','version',v));
    if result->>'kind'<>'reschedule' then raise exception 'Fixture: change not approved'; end if;
    pintart_test_result:=public.pintart_admin_state('load','{}');p:=pintart_test_result->'payload';v:=(pintart_test_result->>'version')::integer;
    execute 'reset role';
    if not exists(select 1 from pintart_core.appointments where id=aid and start_time='09:30'::time and status='Confirmado')
       or not exists(select 1 from pintart_core.pix_movements where appointment_id=aid and amount=25 and movement_type='advance')
    then raise exception 'Fixture: change did not preserve advance'; end if;
    execute 'set local role authenticated';
    perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
    ch:=public.pintart_portal('change_request',jsonb_build_object('appointment_id',aid,'kind','cancel'));
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
    begin
      perform public.pintart_portal('admin_decide',jsonb_build_object('id',ch->>'id','decision','approve','version',v));
      raise exception 'Fixture: cancellation without refund';
    exception when invalid_parameter_value then null; end;
    refund:=jsonb_build_object('id','stage8_fixture_refund','date',(now() at time zone 'America/Sao_Paulo')::date,'type','Saída','status','Pago','method','Pix','amount',25,'pixRefundFor','stage8_fixture_advance','pixBankRef','STAGE8FIXTUREREFUND');
    p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(refund));
    perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));v:=v+1;
    result:=public.pintart_portal('admin_decide',jsonb_build_object('id',ch->>'id','decision','approve','version',v));
    execute 'reset role';
    if not exists(select 1 from pintart_core.appointments where id=aid and status='Cancelado') then raise exception 'Fixture: cancellation missing'; end if;
    if (select count(*) from pintart_private.portal_changes where appointment_id=aid and status='Aprovado')<>2 then raise exception 'Fixture: missing change audit'; end if;
    raise exception 'rollback_stage8_fixture' using errcode='P0002';
  exception when no_data_found then
    if sqlerrm<>'rollback_stage8_fixture' then raise; end if;
  end;
  if (select version from public.pintart_state where id=1)<>basev then raise exception 'Fixture was not rolled back'; end if;
end $test$;
do $test$
declare pintart_test_result jsonb; p jsonb; draft jsonb; v integer; basev integer; admin_id uuid; c1 uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid();
 d date:=(now() at time zone 'America/Sao_Paulo')::date+1; today date:=(now() at time zone 'America/Sao_Paulo')::date;
 w1 jsonb; w2 jsonb; res jsonb; req jsonb; aid text; aid2 text:='stage9_fixture_second';
begin
 select payload,version into strict p,basev from public.pintart_state where id=1;
 select user_id into strict admin_id from pintart_private.admins limit 1;
 begin
   insert into auth.users(id,email,email_confirmed_at,role,aud) values
     (c1,'pintart-stage9-a@example.invalid',now(),'authenticated','authenticated'),
     (c2,'pintart-stage9-b@example.invalid',now(),'authenticated','authenticated');
   p:=p||jsonb_build_object('clients',(p->'clients')||jsonb_build_array(
     jsonb_build_object('id','stage9_fixture_a','name','Fixture A','email','pintart-stage9-a@example.invalid','cashback',0,'noshow',0,'consent',false),
     jsonb_build_object('id','stage9_fixture_b','name','Fixture B','email','pintart-stage9-b@example.invalid','cashback',50,'noshow',0,'consent',false)),
     'services',(p->'services')||'[{"id":"stage9_fixture_service","name":"Fixture","price":100,"duration":60,"active":true}]'::jsonb,
     'appointments',(p->'appointments')||jsonb_build_array(
       jsonb_build_object('id','stage9_fixture_blocker','client','stage9_fixture_a','service','stage9_fixture_service','date',d,'time','09:00','duration',60,'price',100,'status','Confirmado','extras',0),
       jsonb_build_object('id',aid2,'client','stage9_fixture_b','service','stage9_fixture_service','date',d+1,'time','09:00','duration',60,'price',100,'status','Confirmado','extras',0)),
     'settings',(p->'settings')||'{"publicOpen":true,"portalWait":true,"portalCashback":true,"loyalty":true,"cashback":5,"waitMinutes":45,"days":"domingo, segunda, terça, quarta, quinta, sexta e sábado","months":3,"start":"09:00","end":"10:00","noShowAction":"Alerta interno"}'::jsonb);
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
   perform public.pintart_admin_state('save',jsonb_build_object('version',basev,'patch',p,'remove','[]'::jsonb));v:=basev+1;
   set constraints all immediate;
   execute 'set local role authenticated';
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
   w1:=public.pintart_portal('wait_join',jsonb_build_object('service_id','stage9_fixture_service','date',d,'period','any'));
   if w1->>'status'<>'Aguardando' then raise exception 'Fixture: offered occupied slot'; end if;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   w2:=public.pintart_portal('wait_join',jsonb_build_object('service_id','stage9_fixture_service','date',d,'period','any'));
   if w2->>'status'<>'Aguardando' or jsonb_array_length(public.pintart_portal('mine','{}')->'waitlist')<>1 then raise exception 'Fixture: queue isolation'; end if;
   execute 'reset role';
   -- All writes in this transaction share now(), so establish explicit FIFO ordering in the fixture.
   update pintart_private.portal_waitlist set created_at=now()-interval '1 second' where id=(w1->>'id')::uuid;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
   p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'='stage9_fixture_blocker' then x||'{"status":"Cancelado"}'::jsonb else x end) from jsonb_array_elements(p->'appointments') x));
   perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));v:=v+1;
   perform pintart_private.refresh_waitlist();
   if (select status from pintart_private.portal_waitlist where id=(w1->>'id')::uuid)<>'Ofertada' or
      (select status from pintart_private.portal_waitlist where id=(w2->>'id')::uuid)<>'Aguardando' then raise exception 'Fixture: FIFO or overlap failure'; end if;
   execute 'set local role authenticated';
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   begin
     perform public.pintart_portal('wait_accept',jsonb_build_object('id',w1->>'id'));
     raise exception 'Fixture: another customer accepted offer';
   exception when invalid_parameter_value then null; end;
   execute 'reset role';
   update pintart_private.portal_waitlist set expires_at=now()-interval '1 second' where id=(w1->>'id')::uuid;
   perform pintart_private.refresh_waitlist();
   if (select status from pintart_private.portal_waitlist where id=(w1->>'id')::uuid)<>'Expirada'
      or (select status from pintart_private.portal_waitlist where id=(w2->>'id')::uuid)<>'Ofertada' then raise exception 'Fixture: expired slot not reoffered'; end if;
   execute 'set local role authenticated';
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   res:=public.pintart_portal('wait_accept',jsonb_build_object('id',w2->>'id'));
   if res->>'status'<>'Aceita' then raise exception 'Fixture: offer not accepted'; end if;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal1')::text,true);
   begin
     perform public.pintart_portal('admin_waitlist','{}');
     raise exception 'Fixture: AAL1 admin waitlist';
   exception when insufficient_privilege then null; end;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
   res:=public.pintart_portal('admin_decide',jsonb_build_object('id',res->>'request_id','decision','approve','version',v));
   aid:=res->>'appointment_id';pintart_test_result:=public.pintart_admin_state('load','{}');p:=pintart_test_result->'payload';v:=(pintart_test_result->>'version')::integer;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   req:=public.pintart_portal('cashback_request',jsonb_build_object('appointment_id',aid,'amount',30));
   begin
     perform public.pintart_portal('cashback_request',jsonb_build_object('appointment_id',aid2,'amount',51));
     raise exception 'Fixture: insufficient balance allowed';
   exception when invalid_parameter_value then null; end;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c1,'role','authenticated','aal','aal1')::text,true);
   begin
     perform public.pintart_portal('cashback_withdraw',jsonb_build_object('id',req->>'id'));
     raise exception 'Fixture: other client withdrew discount';
   exception when invalid_parameter_value then null; end;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
   res:=public.pintart_portal('admin_decide',jsonb_build_object('id',req->>'id','decision','approve','version',v));
   pintart_test_result:=public.pintart_admin_state('load','{}');p:=pintart_test_result->'payload';v:=(pintart_test_result->>'version')::integer;
   if (select (x->>'cashback')::numeric from jsonb_array_elements(p->'clients') x where x->>'id'='stage9_fixture_b')<>20
      then raise exception 'Fixture: balance not deducted'; end if;
   draft:=jsonb_set(p,'{clients}',(select jsonb_agg(case when x->>'id'='stage9_fixture_b' then x||'{"cashback":50}'::jsonb else x end) from jsonb_array_elements(p->'clients') x));
   begin
     perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',draft,'remove','[]'::jsonb));
     raise exception 'Fixture: unaudited balance alteration';
   exception when check_violation then null; end;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   req:=public.pintart_portal('change_request',jsonb_build_object('appointment_id',aid,'kind','cancel'));
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
   perform public.pintart_portal('admin_decide',jsonb_build_object('id',req->>'id','decision','approve','version',v));
   pintart_test_result:=public.pintart_admin_state('load','{}');p:=pintart_test_result->'payload';v:=(pintart_test_result->>'version')::integer;
   if (select (x->>'cashback')::numeric from jsonb_array_elements(p->'clients') x where x->>'id'='stage9_fixture_b')<>50
      then raise exception 'Fixture: discount not restored'; end if;
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   req:=public.pintart_portal('cashback_request',jsonb_build_object('appointment_id',aid2,'amount',10));
   perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
   perform public.pintart_portal('admin_decide',jsonb_build_object('id',req->>'id','decision','approve','version',v));
   pintart_test_result:=public.pintart_admin_state('load','{}');p:=pintart_test_result->'payload';v:=(pintart_test_result->>'version')::integer;
   p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'=aid2 then x||jsonb_build_object('status','Concluído','cost',0,'completedAt',today,'paymentMethod','Pix') else x end) from jsonb_array_elements(p->'appointments') x));
   p:=jsonb_set(p,'{clients}',(select jsonb_agg(case when x->>'id'='stage9_fixture_b' then x||'{"cashback":44.5}'::jsonb else x end) from jsonb_array_elements(p->'clients') x));
   draft:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','stage9_fixture_ledger','date',today,'type','Entrada','status','Pago','method','Pix','amount',100,'appointmentId',aid2)));
   begin
     perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',draft,'remove','[]'::jsonb));
     raise exception 'Fixture: gross instead of net received';
   exception when check_violation then null; end;
   p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','stage9_fixture_ledger','date',today,'type','Entrada','status','Pago','method','Pix','amount',90,'appointmentId',aid2)));
   perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));
   perform set_config('request.jwt.claims',jsonb_build_object('sub',c2,'role','authenticated','aal','aal1')::text,true);
   res:=public.pintart_portal('mine','{}');
   if (res->>'cashback')::numeric<>44.5 or not exists(select 1 from jsonb_array_elements(res->'cashback_requests') x where x->>'status'='Resgatado')
      then raise exception 'Fixture: wrong redemption history'; end if;
   execute 'reset role';
   raise exception 'rollback_stage9_fixture' using errcode='P0002';
 exception when no_data_found then
   if sqlerrm<>'rollback_stage9_fixture' then raise; end if;
 end;
 if (select version from public.pintart_state where id=1)<>basev then raise exception 'Fixture not rolled back';end if;
end $test$;
do $test$
declare pintart_test_result jsonb; p jsonb; v integer; basev integer; uid uuid; c uuid:=gen_random_uuid(); d date:=(now() at time zone 'America/Sao_Paulo')::date; req jsonb; draft jsonb;
begin
 select payload,version into strict p,basev from public.pintart_state where id=1;
 select user_id into strict uid from pintart_private.admins limit 1;
 begin
 insert into auth.users(id,email,email_confirmed_at,role,aud) values(c,'pintart-full-credit@example.invalid',now(),'authenticated','authenticated');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role','authenticated','aal','aal2')::text,true);
 p:=p||jsonb_build_object('clients',(p->'clients')||'[{"id":"full_credit_fixture_c","name":"Fixture","email":"pintart-full-credit@example.invalid","cashback":50,"noshow":0,"consent":false}]'::jsonb,
 'services',(p->'services')||'[{"id":"full_credit_fixture_s","name":"Fixture","price":50,"duration":60,"active":true}]'::jsonb,
 'appointments',(p->'appointments')||jsonb_build_array(jsonb_build_object('id','full_credit_fixture_a','client','full_credit_fixture_c','service','full_credit_fixture_s','date',d+1,'time','09:00','duration',60,'price',50,'status','Confirmado','extras',0)),
 'settings',(p->'settings')||'{"loyalty":true,"cashback":5,"portalCashback":true}'::jsonb);
 perform public.pintart_admin_state('save',jsonb_build_object('version',basev,'patch',p,'remove','[]'::jsonb));
 set constraints all immediate;execute 'set local role authenticated';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',c,'role','authenticated','aal','aal1')::text,true);
 req:=public.pintart_portal('cashback_request',jsonb_build_object('appointment_id','full_credit_fixture_a','amount',50));
 perform set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role','authenticated','aal','aal2')::text,true);
 perform public.pintart_portal('admin_decide',jsonb_build_object('id',req->>'id','decision','approve','version',basev+1));
 pintart_test_result:=public.pintart_admin_state('load','{}');p:=pintart_test_result->'payload';v:=(pintart_test_result->>'version')::integer;
 p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'='full_credit_fixture_a' then x||jsonb_build_object('status','Concluído','completedAt',d,'cost',0,'paymentMethod','Cashback') else x end) from jsonb_array_elements(p->'appointments') x));
 p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','full_credit_fixture_l','date',d,'type','Entrada','method','Cashback','status','Pago','amount',0,'appointmentId','full_credit_fixture_a')));
 perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));
 execute 'reset role';
 if not exists(select 1 from pintart_core.ledger_entries where id='full_credit_fixture_l' and amount=0 and payment_method='Cashback')
 then raise exception 'Fixture: fully redeemed service missing';end if;
 if (select cashback from pintart_core.clients where id='full_credit_fixture_c')<>0 then raise exception 'Fixture: cashback credited on cashback';end if;
 raise exception 'rollback_full_credit_fixture' using errcode='P0002';
 exception when no_data_found then if sqlerrm<>'rollback_full_credit_fixture' then raise;end if;end;
 if (select version from public.pintart_state where id=1)<>basev then raise exception 'Fixture not rolled back';end if;
end $test$;
do $test$
begin
 begin
  perform pintart_private.refresh_automation();
  perform pintart_private.refresh_waitlist();
  raise exception 'rollback_cron_fixture' using errcode='P0002';
 exception when no_data_found then if sqlerrm<>'rollback_cron_fixture' then raise;end if;end;
end $test$;

-- Stock package fixture: adoption, purchased lots, expiry, consumption, cost and disposal.
do $test$
declare p jsonb; base jsonb; draft jsonb; res jsonb; v integer; initial_v integer; uid uuid;
 d date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 select payload,version into strict p,initial_v from public.pintart_state where id=1;base:=p;
 select user_id into strict uid from pintart_private.admins limit 1;
 begin
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role','authenticated','aal','aal2')::text,true);
  p:=p||jsonb_build_object('stock',(p->'stock')||'[
   {"id":"fixture12_stock","name":"Tracked fixture","pack":10,"cost":20,"sealed":0,"open":0,"usage":1,"min":1,"measure":"g","trackPackages":true},
   {"id":"fixture12_legacy","name":"Legacy fixture","pack":10,"cost":30,"sealed":1,"open":2,"usage":1,"min":1,"measure":"g"}]'::jsonb,
   'clients',(p->'clients')||'[{"id":"fixture12_client","name":"Synthetic","email":"fixture12@example.invalid","cashback":0,"noshow":0}]'::jsonb,
   'services',(p->'services')||'[{"id":"fixture12_service","name":"Fixture","duration":60,"price":50,"active":true}]'::jsonb,
   'appointments',(p->'appointments')||jsonb_build_array(jsonb_build_object('id','fixture12_a','client','fixture12_client','service','fixture12_service','date',d,'time','10:00','duration',60,'price',50,'status','Confirmado','extras',0)),
   'stockPackages',coalesce(p->'stockPackages','[]'::jsonb),
   'settings',(p->'settings')||'{"loyalty":false}'::jsonb);
  res:=public.pintart_admin_state('save',jsonb_build_object('version',initial_v,'patch',p,'remove','[]'::jsonb));v:=initial_v+1;
  p:=jsonb_set(p,'{stock}',(select jsonb_agg(case when x->>'id'='fixture12_stock' then x||'{"sealed":3}'::jsonb when x->>'id'='fixture12_legacy' then x||'{"trackPackages":true}'::jsonb else x end) from jsonb_array_elements(p->'stock') x));
  p:=jsonb_set(p,'{movements}',(p->'movements')||jsonb_build_array(
   jsonb_build_object('id','fixture12_buy1','product','fixture12_stock','date',d,'type','Compra','qty',20,'purchaseId','fixture12_p1'),
   jsonb_build_object('id','fixture12_buy2','product','fixture12_stock','date',d-5,'type','Compra','qty',10,'purchaseId','fixture12_p2')));
  p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(
   jsonb_build_object('id','fixture12_l1','date',d,'type','Saída','amount',40,'status','Pago','method','Pix','purchaseId','fixture12_p1'),
   jsonb_build_object('id','fixture12_l2','date',d-5,'type','Saída','amount',10,'status','Pago','method','Pix','purchaseId','fixture12_p2')));
  select jsonb_set(p,'{stockPackages}',(p->'stockPackages')||jsonb_agg(jsonb_build_object('id',id,'product',product,'lot',lot,'expiry',expiry,'supplier',null,'acquiredOn',acquired,'purchaseId',purchase,'pack',10,'cost',cost,'initialQty',initial_qty,'initialStatus',init_status,'remaining',initial_qty,'status',init_status) order by id)) into p
  from (values
   ('fixture12_pack_a','fixture12_stock','A',d+5,d,'fixture12_p1',20,10,'sealed'),
   ('fixture12_pack_b','fixture12_stock','A',d+5,d,'fixture12_p1',20,10,'sealed'),
   ('fixture12_pack_expired','fixture12_stock','B',d-1,d-5,'fixture12_p2',10,10,'sealed'),
   ('fixture12_init_sealed','fixture12_legacy','',null,d,null,30,10,'sealed'),
   ('fixture12_init_open','fixture12_legacy','',null,d,null,30,2,'open')) f(id,product,lot,expiry,acquired,purchase,cost,initial_qty,init_status);
  res:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));v:=v+1;
  if res->'payload' is distinct from p then raise exception 'Package purchase roundtrip';end if;
  -- A balance cannot be altered or tracking disabled manually.
  draft:=jsonb_set(p,'{stock}',(select jsonb_agg(case when x->>'id'='fixture12_stock' then x||'{"sealed":99}'::jsonb else x end) from jsonb_array_elements(p->'stock') x));
  begin perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',draft,'remove','[]'::jsonb));raise exception 'Invalid aggregate accepted';exception when check_violation then null;end;
  draft:=jsonb_set(p,'{stockPackages}',(select jsonb_agg(case when x->>'id'='fixture12_pack_a' then x||'{"cost":0}'::jsonb else x end) from jsonb_array_elements(p->'stockPackages') x));
  begin perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',draft,'remove','[]'::jsonb));raise exception 'Package cost edited';exception when check_violation then null;end;
  draft:=jsonb_set(p,'{stockPackages}',(select jsonb_agg(case when x->>'id'='fixture12_pack_expired' then x||'{"status":"open"}'::jsonb else x end) from jsonb_array_elements(p->'stockPackages') x));
  draft:=jsonb_set(draft,'{stock}',(select jsonb_agg(case when x->>'id'='fixture12_stock' then x||'{"sealed":2,"open":10}'::jsonb else x end) from jsonb_array_elements(draft->'stock') x));
  draft:=jsonb_set(draft,'{movements}',(p->'movements')||jsonb_build_array(jsonb_build_object('id','fixture12_badopen','product','fixture12_stock','date',d,'type','Abertura','qty',10,'packageId','fixture12_pack_expired')));
  begin perform public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',draft,'remove','[]'::jsonb));raise exception 'Expired package opened';exception when check_violation then null;end;
  -- Consume four units at actual package cost, retaining all history.
  p:=jsonb_set(p,'{stockPackages}',(select jsonb_agg(case when x->>'id'='fixture12_pack_a' then x||'{"status":"open","remaining":6}'::jsonb else x end) from jsonb_array_elements(p->'stockPackages') x));
  p:=jsonb_set(p,'{stock}',(select jsonb_agg(case when x->>'id'='fixture12_stock' then x||'{"sealed":2,"open":6}'::jsonb else x end) from jsonb_array_elements(p->'stock') x));
  p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'='fixture12_a' then x||jsonb_build_object('status','Concluído','cost',8,'completedAt',d,'paymentMethod','Pix') else x end) from jsonb_array_elements(p->'appointments') x));
  p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(jsonb_build_object('id','fixture12_receipt','date',d,'type','Entrada','amount',50,'status','Pago','method','Pix','appointmentId','fixture12_a')));
  p:=jsonb_set(p,'{movements}',(p->'movements')||jsonb_build_array(
    jsonb_build_object('id','fixture12_open','product','fixture12_stock','date',d,'type','Abertura','qty',10,'packageId','fixture12_pack_a','appointmentId','fixture12_a'),
    jsonb_build_object('id','fixture12_use','product','fixture12_stock','date',d,'type','Baixa','qty',4,'packageId','fixture12_pack_a','appointmentId','fixture12_a')));
  res:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));v:=v+1;
  p:=jsonb_set(p,'{stockPackages}',(select jsonb_agg(case when x->>'id'='fixture12_pack_expired' then x||'{"status":"discarded","remaining":0}'::jsonb else x end) from jsonb_array_elements(p->'stockPackages') x));
  p:=jsonb_set(p,'{stock}',(select jsonb_agg(case when x->>'id'='fixture12_stock' then x||'{"sealed":1}'::jsonb else x end) from jsonb_array_elements(p->'stock') x));
  p:=jsonb_set(p,'{movements}',(p->'movements')||jsonb_build_array(jsonb_build_object('id','fixture12_discard','product','fixture12_stock','date',d,'type','Ajuste','qty',-10,'packageId','fixture12_pack_expired','note','Descarte: validade')));
  res:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));
  if res->'payload' is distinct from p then raise exception 'Discard parity';end if;
  execute 'reset role';set constraints all immediate;
  if (select status from pintart_core.stock_packages where id='fixture12_pack_expired')<>'discarded'
   or (select remaining from pintart_core.stock_packages where id='fixture12_pack_a')<>6
   or (select count(*) from pintart_core.stock_package_links where movement_id like 'fixture12_%')<>3
   or pintart_core.reconstruct_state() is distinct from p or not pintart_core.snapshot_integrity()
   then raise exception 'Package relational integrity failed';end if;
  if has_table_privilege('authenticated','pintart_core.stock_packages','SELECT') or has_table_privilege('anon','pintart_core.stock_package_links','SELECT') then raise exception 'Package permission leak';end if;
  raise exception 'rollback_fixture12' using errcode='P0002';
 exception when no_data_found then if sqlerrm<>'rollback_fixture12' then raise;end if;end;
 if (select version from pintart_private.state_head where id=1)<>initial_v or pintart_core.reconstruct_state() is distinct from base then raise exception 'Fixture not rolled back';end if;
end $test$;
