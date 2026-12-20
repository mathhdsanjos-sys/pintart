-- Stage 10A: lossless relational snapshot and versioned administrative RPC.
-- The existing table remains available until the new client is deployed.
lock table public.pintart_state in share row exclusive mode;

create table pintart_core.record_shape (
 collection text not null check(collection in ('clients','suppliers','stock','services','revisions','appointments','movements','ledger')),
 row_id text not null, ordinal integer not null check(ordinal>0),
 extras jsonb not null check(jsonb_typeof(extras)='object'),
 representation jsonb not null check(jsonb_typeof(representation)='object'),
 absent text[] not null,
 primary key(collection,row_id),
 unique(collection,ordinal) deferrable initially deferred
);
create table pintart_core.flex_records (
 collection text not null check(collection in ('kits','wait','rules','notices','gallery','products','courses','exam')),
 row_id text not null, ordinal integer not null check(ordinal>0),
 attributes jsonb not null check(jsonb_typeof(attributes)='object' and not (attributes ? 'id')),
 primary key(collection,row_id),
 unique(collection,ordinal) deferrable initially deferred
);
create table pintart_core.document_properties (
 section text not null check(section in ('root','settings','shopping')),
 property text not null, value jsonb not null,
 primary key(section,property)
);
alter table pintart_core.record_shape enable row level security;
alter table pintart_core.flex_records enable row level security;
alter table pintart_core.document_properties enable row level security;
revoke all on table pintart_core.record_shape,pintart_core.flex_records,pintart_core.document_properties from public,anon,authenticated;

-- Original wire field names, mapped from typed columns. Shape metadata stores
-- only unmodeled attributes, absent keys and legacy formatting differences.
create view pintart_core.typed_records with (security_invoker=true) as
 select 'clients'::text collection,id row_id,jsonb_build_object('id',id,'name',name,'email',email,'phone',phone,'birth',birth_date,'last',last_visit,'cashback',cashback,'noshow',no_show_count,'consent',consent) typed
 from pintart_core.clients
 union all select 'suppliers',id,jsonb_build_object('id',id,'name',name,'cat',category,'phone',phone) from pintart_core.suppliers
 union all select 'stock',id,jsonb_build_object('id',id,'name',name,'brand',brand,'cat',category,'measure',unit,'pack',pack_size,'cost',pack_cost,'sealed',sealed_units,'open',open_quantity,'min',minimum_units,'usage',average_usage,'supplier',supplier_id) from pintart_core.stock_items
 union all select 'services',id,jsonb_build_object('id',id,'name',name,'cat',category,'price',base_price,'duration',duration_minutes,'maintenance',maintenance_days,'max',maximum_days,'active',active,'secondary',secondary) from pintart_core.services
 union all select 'revisions',id,jsonb_build_object('id',id,'service',service_id,'date',effective_date,'price',price) from pintart_core.price_revisions
 union all select 'appointments',id,jsonb_build_object('id',id,'client',client_id,'service',service_id,'date',appointment_date,'time',to_char(start_time,'HH24:MI'),'duration',duration_minutes,'price',price,'status',status,'extras',repair_count,'cost',cost,'completedAt',completed_at,'paymentMethod',payment_method) from pintart_core.appointments
 union all select 'movements',id,jsonb_build_object('id',id,'date',movement_date,'product',stock_item_id,'type',movement_type,'qty',quantity,'appointmentId',appointment_id,'purchaseId',purchase_id) from pintart_core.stock_movements
 union all select 'ledger',id,jsonb_build_object('id',id,'date',entry_date,'type',entry_type,'desc',description,'cat',category,'amount',amount,'status',status,'method',payment_method,'appointmentId',appointment_id,'purchaseId',purchase_id) from pintart_core.ledger_entries;
revoke all on pintart_core.typed_records from public,anon,authenticated;

create function pintart_core.sync_document_metadata(p jsonb) returns void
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
revoke all on function pintart_core.sync_document_metadata(jsonb) from public,anon,authenticated;

create function pintart_core.reconstruct_state() returns jsonb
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
revoke all on function pintart_core.reconstruct_state() from public,anon,authenticated;

-- Verify a row exists in both the shape table and typed storage.
create function pintart_core.snapshot_integrity() returns boolean
language sql stable set search_path='' as $$
 select not exists(select 1 from pintart_core.typed_records t full join pintart_core.record_shape m using(collection,row_id)
   where t.row_id is null or m.row_id is null)
$$;
revoke all on function pintart_core.snapshot_integrity() from public,anon,authenticated;

select pintart_core.sync_document_metadata(payload) from public.pintart_state where id=1;
do $check$
begin
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from (select payload from public.pintart_state where id=1)
   then raise exception 'Reconstrução relacional não preservou todos os dados; migração abortada.';end if;
end $check$;

create function pintart_core.sync_metadata_after_write() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if (select auth.uid()) is null or not (select pintart_private.is_admin()) then raise exception 'Acesso negado' using errcode='42501'; end if;
 perform pintart_core.sync_document_metadata(new.payload);
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from new.payload
   then raise exception 'Falha de integridade da reconstrução relacional' using errcode='23514'; end if;
 return new;
end $$;
revoke all on function pintart_core.sync_metadata_after_write() from public,anon,authenticated;
create trigger pintart_z_metadata_after_update after update on public.pintart_state
 for each row execute function pintart_core.sync_metadata_after_write();

-- The new admin API reads relational data and sends only altered sections.
-- Authorization is in the private definer; the exposed RPC is invoker-only.
create function pintart_private.admin_state_dispatch(action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v integer; prior jsonb; p jsonb; removed text[]; uid uuid:=(select auth.uid());
begin
 if uid is null or not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2'
  then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501'; end if;
 if action='load' then
   select payload,version into strict prior,v from public.pintart_state where id=1 for share;
 elsif action='save' then
   select payload,version into strict prior,v from public.pintart_state where id=1 for update;
   if args->>'version' is null or (args->>'version')::integer<>v then raise exception 'Outra sessão alterou os dados. Recarregue antes de salvar.' using errcode='40001';end if;
 else raise exception 'Operação inválida.' using errcode='22023';end if;
 p:=pintart_core.reconstruct_state();
 if not pintart_core.snapshot_integrity() or p is distinct from prior or (select source_version from pintart_core.sync_cursor where id=1) is distinct from v
    then raise exception 'Dados relacionais inconsistentes. Não é seguro prosseguir.' using errcode='23514';end if;
 if action='save' then
   if jsonb_typeof(args->'patch') is distinct from 'object' or jsonb_typeof(args->'remove') is distinct from 'array'
     or exists(select 1 from jsonb_array_elements(args->'remove') x where jsonb_typeof(x)<>'string')
     then raise exception 'Alterações inválidas.' using errcode='22023'; end if;
   select coalesce(array_agg(x),'{}'::text[]) into removed from jsonb_array_elements_text(args->'remove') x;
   p:=(p||(args->'patch'))-removed;
   if p=prior then return jsonb_build_object('version',v,'payload',p);end if;
   update public.pintart_state set payload=p,version=v+1 where id=1 and version=v;
   if not found then raise exception 'Outra sessão alterou os dados. Recarregue.' using errcode='40001';end if;
   v:=v+1;
 end if;
 return jsonb_build_object('version',v,'payload',p);
end $$;
revoke all on function pintart_private.admin_state_dispatch(text,jsonb) from public,anon,authenticated;
grant execute on function pintart_private.admin_state_dispatch(text,jsonb) to authenticated;
create function public.pintart_admin_state(action text,args jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' as $$
 select pintart_private.admin_state_dispatch(action,args)
$$;
revoke all on function public.pintart_admin_state(text,jsonb) from public,anon,authenticated;
grant execute on function public.pintart_admin_state(text,jsonb) to authenticated;

-- Round-trip test of every operational collection, shapes, and the RPC using
-- real role switching. All synthetic records and audit writes are rolled back.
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
