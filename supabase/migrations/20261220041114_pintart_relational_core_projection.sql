begin;
-- Stage 5: private typed projection, not a second write API.
-- The document remains canonical during the transition; all writes + projection commit atomically.
lock table public.pintart_state in share row exclusive mode;
create schema pintart_core;
revoke all on schema pintart_core from public, anon, authenticated;

create table pintart_core.clients(
 id text primary key, name text not null check(length(trim(name))>0),
 email text not null check(email=lower(trim(email)) and length(email)>0),
 phone text, birth_date date, last_visit date,
 cashback numeric not null check(cashback>=0), no_show_count integer not null check(no_show_count>=0),
 consent boolean not null,
 constraint pintart_client_email_unique unique(email) deferrable initially deferred,
 constraint pintart_client_phone_unique unique(phone) deferrable initially deferred
);
create table pintart_core.suppliers(
 id text primary key, name text not null check(length(trim(name))>0), category text not null, phone text
);
create table pintart_core.stock_items(
 id text primary key, name text not null check(length(trim(name))>0), brand text not null, category text not null, unit text not null,
 pack_size numeric not null check(pack_size>0), pack_cost numeric not null check(pack_cost>=0),
 sealed_units integer not null check(sealed_units>=0 and sealed_units<=1000000),
 open_quantity numeric not null check(open_quantity>=0 and open_quantity<=pack_size),
 minimum_units numeric not null check(minimum_units>=0), average_usage numeric not null check(average_usage>0),
 supplier_id text references pintart_core.suppliers(id) deferrable initially deferred
);
create table pintart_core.services(
 id text primary key, name text not null check(length(trim(name))>0), category text not null,
 base_price numeric not null check(base_price>=0), duration_minutes integer not null check(duration_minutes between 5 and 1440),
 maintenance_days integer not null check(maintenance_days>=0),
 maximum_days integer not null check(maximum_days>=0), active boolean not null, secondary boolean not null
);
create table pintart_core.price_revisions(
 id text primary key, service_id text not null references pintart_core.services(id) deferrable initially deferred,
 effective_date date not null, price numeric not null check(price>=0),
 unique(service_id,effective_date) deferrable initially deferred
);
create table pintart_core.appointments(
 id text primary key, client_id text not null references pintart_core.clients(id) deferrable initially deferred,
 service_id text not null references pintart_core.services(id) deferrable initially deferred,
 -- Local civil time for the single studio in America/Sao_Paulo; timezone conversion belongs at API boundaries.
 appointment_date date not null, start_time time not null, duration_minutes integer not null check(duration_minutes between 5 and 1440),
 price numeric not null check(price>=0),
 status text not null check(status in ('Pendente','Confirmado','Concluído','Cancelado','No show')),
 repair_count integer not null check(repair_count between 0 and 10), cost numeric check(cost>=0), completed_at date,
 payment_method text check(payment_method in ('Pix','Cartão','Dinheiro','Transferência')),
 slot tsrange generated always as (tsrange(appointment_date + start_time, appointment_date + start_time + duration_minutes*interval '1 minute','[)')) stored,
 constraint appointment_within_day check(appointment_date + start_time + duration_minutes*interval '1 minute' <= appointment_date + interval '1 day'),
 constraint completed_requires_payment check(status<>'Concluído' or (completed_at is not null and cost is not null and payment_method is not null)),
 constraint no_overlapping_appointments exclude using gist(slot with &&)
   where (status in ('Pendente','Confirmado','Concluído')) deferrable initially deferred
);
create table pintart_core.stock_movements(
 id text primary key, movement_date date not null,
 stock_item_id text not null references pintart_core.stock_items(id) deferrable initially deferred,
 movement_type text not null check(movement_type in ('Compra','Abertura','Baixa','Ajuste')),
 quantity numeric not null check(movement_type='Ajuste' or quantity>0),
 appointment_id text references pintart_core.appointments(id) deferrable initially deferred,
 purchase_id text unique,
 check(purchase_id is null or movement_type='Compra')
);
create table pintart_core.ledger_entries(
 id text primary key, entry_date date not null, entry_type text not null check(entry_type in ('Entrada','Saída')),
 description text not null, category text not null, amount numeric not null check(amount>=0),
 status text not null check(status in ('Pago','Pendente','A pagar')),
 payment_method text not null check(payment_method in ('Pix','Cartão','Dinheiro','Transferência')),
 appointment_id text unique references pintart_core.appointments(id) deferrable initially deferred,
 purchase_id text unique references pintart_core.stock_movements(purchase_id) deferrable initially deferred,
 check(appointment_id is null or purchase_id is null),
 check(appointment_id is null or (entry_type='Entrada' and status='Pago')),
 check(purchase_id is null or (entry_type='Saída' and status='Pago'))
);
create table pintart_core.sync_cursor(
 id integer primary key check(id=1), source_version integer not null check(source_version>=0),
 synchronized_at timestamptz not null default now()
);

create index core_stock_supplier_idx on pintart_core.stock_items(supplier_id);
create index core_appt_client_idx on pintart_core.appointments(client_id,appointment_date);
create index core_appt_service_idx on pintart_core.appointments(service_id);
create index core_appt_date_idx on pintart_core.appointments(appointment_date,start_time);
create index core_movements_stock_idx on pintart_core.stock_movements(stock_item_id,movement_date);
create index core_movements_appointment_idx on pintart_core.stock_movements(appointment_id);
create index core_ledger_date_idx on pintart_core.ledger_entries(entry_date);
-- The unique indexes cover revisions per service and ledger/movement source references.
alter table pintart_core.clients enable row level security;
alter table pintart_core.suppliers enable row level security;
alter table pintart_core.stock_items enable row level security;
alter table pintart_core.services enable row level security;
alter table pintart_core.price_revisions enable row level security;
alter table pintart_core.appointments enable row level security;
alter table pintart_core.stock_movements enable row level security;
alter table pintart_core.ledger_entries enable row level security;
alter table pintart_core.sync_cursor enable row level security;
revoke all on all tables in schema pintart_core from public, anon, authenticated;

create function pintart_core.sync_state(p jsonb, v integer) returns void
language plpgsql set search_path='' as $$
begin
  delete from pintart_core.ledger_entries d where not exists(select 1 from jsonb_array_elements(p->'ledger') x(j) where j->>'id'=d.id);
  delete from pintart_core.stock_movements d where not exists(select 1 from jsonb_array_elements(p->'movements') x(j) where j->>'id'=d.id);
  delete from pintart_core.appointments d where not exists(select 1 from jsonb_array_elements(p->'appointments') x(j) where j->>'id'=d.id);
  delete from pintart_core.price_revisions d where not exists(select 1 from jsonb_array_elements(p->'revisions') x(j) where j->>'id'=d.id);
  delete from pintart_core.services d where not exists(select 1 from jsonb_array_elements(p->'services') x(j) where j->>'id'=d.id);
  delete from pintart_core.stock_items d where not exists(select 1 from jsonb_array_elements(p->'stock') x(j) where j->>'id'=d.id);
  delete from pintart_core.suppliers d where not exists(select 1 from jsonb_array_elements(p->'suppliers') x(j) where j->>'id'=d.id);
  delete from pintart_core.clients d where not exists(select 1 from jsonb_array_elements(p->'clients') x(j) where j->>'id'=d.id);
  insert into pintart_core.clients as d(id,name,email,phone,birth_date,last_visit,cashback,no_show_count,consent)
    select j->>'id', j->>'name', j->>'email', nullif(j->>'phone',''), nullif(j->>'birth','')::date, nullif(j->>'last','')::date, (j->>'cashback')::numeric, (j->>'noshow')::integer, coalesce((j->>'consent')::boolean,false) from jsonb_array_elements(p->'clients') x(j)
    on conflict(id) do update set name=excluded.name, email=excluded.email, phone=excluded.phone, birth_date=excluded.birth_date, last_visit=excluded.last_visit, cashback=excluded.cashback, no_show_count=excluded.no_show_count, consent=excluded.consent
    where (d.name, d.email, d.phone, d.birth_date, d.last_visit, d.cashback, d.no_show_count, d.consent) is distinct from (excluded.name, excluded.email, excluded.phone, excluded.birth_date, excluded.last_visit, excluded.cashback, excluded.no_show_count, excluded.consent);
  insert into pintart_core.suppliers as d(id,name,category,phone)
    select j->>'id', j->>'name', coalesce(j->>'cat',''), nullif(j->>'phone','') from jsonb_array_elements(p->'suppliers') x(j)
    on conflict(id) do update set name=excluded.name, category=excluded.category, phone=excluded.phone
    where (d.name, d.category, d.phone) is distinct from (excluded.name, excluded.category, excluded.phone);
  insert into pintart_core.stock_items as d(id,name,brand,category,unit,pack_size,pack_cost,sealed_units,open_quantity,minimum_units,average_usage,supplier_id)
    select j->>'id', j->>'name', coalesce(j->>'brand',''), coalesce(j->>'cat',''), coalesce(j->>'measure','un'), (j->>'pack')::numeric, (j->>'cost')::numeric, (j->>'sealed')::integer, (j->>'open')::numeric, (j->>'min')::numeric, (j->>'usage')::numeric, nullif(j->>'supplier','') from jsonb_array_elements(p->'stock') x(j)
    on conflict(id) do update set name=excluded.name, brand=excluded.brand, category=excluded.category, unit=excluded.unit, pack_size=excluded.pack_size, pack_cost=excluded.pack_cost, sealed_units=excluded.sealed_units, open_quantity=excluded.open_quantity, minimum_units=excluded.minimum_units, average_usage=excluded.average_usage, supplier_id=excluded.supplier_id
    where (d.name, d.brand, d.category, d.unit, d.pack_size, d.pack_cost, d.sealed_units, d.open_quantity, d.minimum_units, d.average_usage, d.supplier_id) is distinct from (excluded.name, excluded.brand, excluded.category, excluded.unit, excluded.pack_size, excluded.pack_cost, excluded.sealed_units, excluded.open_quantity, excluded.minimum_units, excluded.average_usage, excluded.supplier_id);
  insert into pintart_core.services as d(id,name,category,base_price,duration_minutes,maintenance_days,maximum_days,active,secondary)
    select j->>'id', j->>'name', coalesce(j->>'cat',''), (j->>'price')::numeric, (j->>'duration')::integer, coalesce((j->>'maintenance')::integer,0), coalesce((j->>'max')::integer,0), (j->>'active')::boolean, coalesce((j->>'secondary')::boolean,false) from jsonb_array_elements(p->'services') x(j)
    on conflict(id) do update set name=excluded.name, category=excluded.category, base_price=excluded.base_price, duration_minutes=excluded.duration_minutes, maintenance_days=excluded.maintenance_days, maximum_days=excluded.maximum_days, active=excluded.active, secondary=excluded.secondary
    where (d.name, d.category, d.base_price, d.duration_minutes, d.maintenance_days, d.maximum_days, d.active, d.secondary) is distinct from (excluded.name, excluded.category, excluded.base_price, excluded.duration_minutes, excluded.maintenance_days, excluded.maximum_days, excluded.active, excluded.secondary);
  insert into pintart_core.price_revisions as d(id,service_id,effective_date,price)
    select j->>'id', j->>'service', (j->>'date')::date, (j->>'price')::numeric from jsonb_array_elements(p->'revisions') x(j)
    on conflict(id) do update set service_id=excluded.service_id, effective_date=excluded.effective_date, price=excluded.price
    where (d.service_id, d.effective_date, d.price) is distinct from (excluded.service_id, excluded.effective_date, excluded.price);
  insert into pintart_core.appointments as d(id,client_id,service_id,appointment_date,start_time,duration_minutes,price,status,repair_count,cost,completed_at,payment_method)
    select j->>'id', j->>'client', j->>'service', (j->>'date')::date, (j->>'time')::time, (j->>'duration')::integer, (j->>'price')::numeric, j->>'status', (j->>'extras')::integer, (j->>'cost')::numeric, nullif(j->>'completedAt','')::date, nullif(j->>'paymentMethod','') from jsonb_array_elements(p->'appointments') x(j)
    on conflict(id) do update set client_id=excluded.client_id, service_id=excluded.service_id, appointment_date=excluded.appointment_date, start_time=excluded.start_time, duration_minutes=excluded.duration_minutes, price=excluded.price, status=excluded.status, repair_count=excluded.repair_count, cost=excluded.cost, completed_at=excluded.completed_at, payment_method=excluded.payment_method
    where (d.client_id, d.service_id, d.appointment_date, d.start_time, d.duration_minutes, d.price, d.status, d.repair_count, d.cost, d.completed_at, d.payment_method) is distinct from (excluded.client_id, excluded.service_id, excluded.appointment_date, excluded.start_time, excluded.duration_minutes, excluded.price, excluded.status, excluded.repair_count, excluded.cost, excluded.completed_at, excluded.payment_method);
  insert into pintart_core.stock_movements as d(id,movement_date,stock_item_id,movement_type,quantity,appointment_id,purchase_id)
    select j->>'id', (j->>'date')::date, j->>'product', j->>'type', (j->>'qty')::numeric, nullif(j->>'appointmentId',''), nullif(j->>'purchaseId','') from jsonb_array_elements(p->'movements') x(j)
    on conflict(id) do update set movement_date=excluded.movement_date, stock_item_id=excluded.stock_item_id, movement_type=excluded.movement_type, quantity=excluded.quantity, appointment_id=excluded.appointment_id, purchase_id=excluded.purchase_id
    where (d.movement_date, d.stock_item_id, d.movement_type, d.quantity, d.appointment_id, d.purchase_id) is distinct from (excluded.movement_date, excluded.stock_item_id, excluded.movement_type, excluded.quantity, excluded.appointment_id, excluded.purchase_id);
  insert into pintart_core.ledger_entries as d(id,entry_date,entry_type,description,category,amount,status,payment_method,appointment_id,purchase_id)
    select j->>'id', (j->>'date')::date, j->>'type', coalesce(j->>'desc',''), coalesce(j->>'cat',''), (j->>'amount')::numeric, j->>'status', j->>'method', nullif(j->>'appointmentId',''), nullif(j->>'purchaseId','') from jsonb_array_elements(p->'ledger') x(j)
    on conflict(id) do update set entry_date=excluded.entry_date, entry_type=excluded.entry_type, description=excluded.description, category=excluded.category, amount=excluded.amount, status=excluded.status, payment_method=excluded.payment_method, appointment_id=excluded.appointment_id, purchase_id=excluded.purchase_id
    where (d.entry_date, d.entry_type, d.description, d.category, d.amount, d.status, d.payment_method, d.appointment_id, d.purchase_id) is distinct from (excluded.entry_date, excluded.entry_type, excluded.description, excluded.category, excluded.amount, excluded.status, excluded.payment_method, excluded.appointment_id, excluded.purchase_id);

  insert into pintart_core.sync_cursor(id,source_version,synchronized_at) values(1,v,now())
    on conflict(id) do update set source_version=excluded.source_version,synchronized_at=excluded.synchronized_at;
end;
$$;
revoke all on function pintart_core.sync_state(jsonb,integer) from public, anon, authenticated;

create function pintart_core.on_state_updated() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if (select auth.uid()) is null or not (select pintart_private.is_admin()) then
    raise exception 'Acesso negado' using errcode='42501';
  end if;
  perform pintart_core.sync_state(new.payload,new.version);
  return new;
end;
$$;
revoke all on function pintart_core.on_state_updated() from public, anon, authenticated;

-- Initial backfill does not update the document or touch the private audit/backup.
select pintart_core.sync_state(payload,version) from public.pintart_state where id=1;
create trigger pintart_sync_core_after_update after update on public.pintart_state
  for each row execute function pintart_core.on_state_updated();

-- Transactional smoke test: exercise real authenticated write path using simulated JWT
-- claims on the database connection. Every fixture mutation (including audit/backup) is rolled back.
do $test$
declare payload_before jsonb; version_before integer; admin_uid uuid; fixture jsonb; changed integer;
begin
  select payload,version into strict payload_before,version_before from public.pintart_state where id=1;
  select user_id into strict admin_uid from pintart_private.admins limit 1;
  fixture:=payload_before||jsonb_build_object(
    'clients',(payload_before->'clients')||'[{"id":"fixture_rel_cliente","name":"Cliente fictícia","email":"pintart-relational-fixture@example.invalid","phone":"","cashback":0,"noshow":0,"consent":false}]'::jsonb,
    'suppliers',(payload_before->'suppliers')||'[{"id":"fixture_rel_fornecedor","name":"Fornecedor fictício","cat":"Materiais","phone":""}]'::jsonb,
    'stock',(payload_before->'stock')||'[{"id":"fixture_rel_insumo","name":"Insumo fictício","pack":10,"cost":20,"sealed":2,"open":0,"usage":1,"min":1,"supplier":"fixture_rel_fornecedor"}]'::jsonb,
    'services',(payload_before->'services')||'[{"id":"fixture_rel_servico","name":"Serviço fictício","price":50,"duration":60,"active":true}]'::jsonb,
    'revisions',(payload_before->'revisions')||'[{"id":"fixture_rel_revisao","service":"fixture_rel_servico","date":"2098-01-01","price":50}]'::jsonb,
    'appointments',(payload_before->'appointments')||'[{"id":"fixture_rel_atendimento","client":"fixture_rel_cliente","service":"fixture_rel_servico","date":"2098-01-01","time":"09:00","duration":60,"price":50,"status":"Concluído","extras":0,"cost":10,"completedAt":"2098-01-01","paymentMethod":"Cartão"}]'::jsonb,
    'movements',(payload_before->'movements')||'[{"id":"fixture_rel_movimento","date":"2098-01-01","product":"fixture_rel_insumo","type":"Compra","qty":20,"purchaseId":"fixture_rel_compra"}]'::jsonb,
    'ledger',(payload_before->'ledger')||'[{"id":"fixture_rel_receita","date":"2098-01-01","type":"Entrada","amount":50,"status":"Pago","method":"Cartão","appointmentId":"fixture_rel_atendimento"},{"id":"fixture_rel_despesa","date":"2098-01-01","type":"Saída","amount":40,"status":"Pago","method":"Pix","purchaseId":"fixture_rel_compra"}]'::jsonb
  );
  begin
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_uid,'role','authenticated','aal','aal2')::text,true);
    execute 'set local role authenticated';
    update public.pintart_state set payload=fixture,version=version_before+1 where id=1 and version=version_before;
    get diagnostics changed=row_count;
    execute 'reset role';
    if changed<>1 then raise exception 'Core fixture: authenticated write refused'; end if;
    set constraints all immediate;
    if not exists(select 1 from pintart_core.appointments a join pintart_core.clients c on c.id=a.client_id join pintart_core.services s on s.id=a.service_id join pintart_core.ledger_entries l on l.appointment_id=a.id where a.id='fixture_rel_atendimento' and a.price=l.amount and l.amount=50 and a.cost=10) then
      raise exception 'Core fixture: operational projection missing';
    end if;
    if not exists(select 1 from pintart_core.ledger_entries l join pintart_core.stock_movements m on m.purchase_id=l.purchase_id join pintart_core.stock_items i on i.id=m.stock_item_id join pintart_core.suppliers s on s.id=i.supplier_id where l.id='fixture_rel_despesa' and l.amount=40 and m.quantity=20) then
      raise exception 'Core fixture: purchase projection missing';
    end if;
    if (select source_version from pintart_core.sync_cursor where id=1)<>version_before+1 then raise exception 'Core fixture: version mismatch'; end if;
    begin
      insert into pintart_core.appointments(id,client_id,service_id,appointment_date,start_time,duration_minutes,price,status,repair_count)
        values('fixture_rel_overlap','fixture_rel_cliente','fixture_rel_servico','2098-01-01','09:30',30,50,'Confirmado',0);
      raise exception 'Core fixture: overlapping appointment accepted';
    exception when exclusion_violation then null; end;
    begin
      insert into pintart_core.appointments(id,client_id,service_id,appointment_date,start_time,duration_minutes,price,status,repair_count)
        values('fixture_rel_missing_fk','fixture_rel_inexistent','fixture_rel_servico','2098-01-01','11:00',30,50,'Confirmado',0);
      raise exception 'Core fixture: nonexistent client accepted';
    exception when foreign_key_violation then null; end;
    begin
      insert into pintart_core.clients(id,name,email,cashback,no_show_count,consent)
        values('fixture_rel_duplicate','Duplicado','pintart-relational-fixture@example.invalid',0,0,false);
      raise exception 'Core fixture: duplicate email accepted';
    exception when unique_violation then null; end;
    begin
      update pintart_core.stock_items set open_quantity=-1 where id='fixture_rel_insumo';
      raise exception 'Core fixture: negative stock accepted';
    exception when check_violation then null; end;
    raise exception using errcode='PZ001',message='rollback fictitious records';
  exception when sqlstate 'PZ001' then null;
  end;
  if (select version from public.pintart_state where id=1)<>version_before
     or (select payload from public.pintart_state where id=1) is distinct from payload_before
     or (select source_version from pintart_core.sync_cursor where id=1)<>version_before
     or exists(select 1 from pintart_core.clients where id='fixture_rel_cliente') then
    raise exception 'Core fixture: test did not roll back';
  end if;
end
$test$;
commit;
