-- Incorporate physical-package validity in the existing free scheduler.
create or replace function pintart_private.validate_stock_packages(p jsonb, prior jsonb) returns void
language plpgsql set search_path='' as $$
declare rows jsonb:=coalesce(p->'stockPackages','[]'::jsonb); old_rows jsonb:=coalesce(prior->'stockPackages','[]'::jsonb);
 current_stock jsonb; old_stock jsonb; current_packages jsonb; old_packages jsonb; old_movements jsonb; appointments jsonb; old_appointments jsonb; purchases jsonb; purchase_ledger jsonb; by_package jsonb;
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
 old_appointments:=pintart_private.record_lookup(prior->'appointments','id');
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
    if a is null or a->>'status'<>'Concluído' or a->>'completedAt'<>m->>'date'
     or (not (old_movements ? (m->>'id')) and old_appointments->(m->>'appointmentId')->>'status'='Concluído') then raise exception 'Movimento sem conclusão vinculada' using errcode='23514';end if;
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
create or replace function pintart_private.refresh_automation() returns integer
language plpgsql security invoker set search_path='' as $$
declare p jsonb; today date:=(now() at time zone 'America/Sao_Paulo')::date;
  run_at timestamptz; affected integer;
begin
  -- Serialize refreshes and keep reads consistent with the canonical state/projection.
  perform pg_advisory_xact_lock(hashtextextended('pintart_automation_refresh',0));
  perform 1 from pintart_private.state_head where id=1 for share;
    select payload into strict p from public.pintart_state where id=1;
  run_at:=clock_timestamp();
  with
    flags as (
      select
        exists(select 1 from jsonb_array_elements(p->'rules') x where x->>'id'='r1' and x->'on'='true'::jsonb) appointment,
        exists(select 1 from jsonb_array_elements(p->'rules') x where x->>'id'='r2' and x->'on'='true'::jsonb) maintenance,
        exists(select 1 from jsonb_array_elements(p->'rules') x where x->>'id'='r3' and x->'on'='true'::jsonb) birthday,
        coalesce(p#>'{settings,loyalty}'='true'::jsonb,false) loyalty
    ),
    stock_available as (
      select i.*,
        case when sh.extras->'trackPackages'='true'::jsonb then lot.sealed_valid else i.sealed_units end usable_sealed,
        case when sh.extras->'trackPackages'='true'::jsonb then lot.open_valid else i.open_quantity end usable_open,
        lot.expired,lot.expiring
      from pintart_core.stock_items i
      left join pintart_core.record_shape sh on sh.collection='stock' and sh.row_id=i.id
      left join lateral (
        select count(*) filter(where status='sealed' and (expires_on is null or expires_on>=today) and acquired_on<=today) sealed_valid,
          coalesce(sum(remaining) filter(where status='open' and (expires_on is null or expires_on>=today) and acquired_on<=today),0) open_valid,
          count(*) filter(where status in ('sealed','open') and expires_on<today) expired,
          count(*) filter(where status in ('sealed','open') and expires_on>=today and expires_on<=today+30) expiring
        from pintart_core.stock_packages b where b.product_id=i.id
      ) lot on true
    ),
    stock_metrics as (
      select i.*, floor((i.usable_open+i.usable_sealed*i.pack_size)/i.average_usage) visits,
       greatest(1,coalesce((p#>>'{settings,weekly}')::numeric,9)) weekly
      from stock_available i
    ),
    maintenance_due as (
      select c.id,c.consent,coalesce(a.appointment_date,c.last_visit)+coalesce(a.maintenance_days,21) as due
      from pintart_core.clients c left join lateral (
        select ap.appointment_date,s.maintenance_days from pintart_core.appointments ap
        join pintart_core.services s on s.id=ap.service_id
        where ap.client_id=c.id and ap.status='Concluído' and not s.secondary and s.maintenance_days>0
        order by ap.appointment_date desc,ap.start_time desc limit 1
      ) a on true
    ),
    candidates as (
      select 'stock'::text kind,i.id subject_id,today due_on,jsonb_build_object('visits',i.visits,'sealed',i.usable_sealed,'open',i.usable_open,'expired',i.expired,'expiring',i.expiring,'reason',
        case when i.expired>0 then 'embalagem vencida: descartar'
        when i.expiring>0 then 'validade em até 30 dias'
        when i.usable_sealed=0 then 'sem embalagem lacrada válida'
        when i.usable_sealed<=i.minimum_units then 'estoque mínimo válido'
        else 'autonomia baixa' end) details
      from stock_metrics i
      where i.usable_sealed=0 or i.usable_sealed<=i.minimum_units or i.expired>0 or i.expiring>0
         or i.visits<coalesce((p#>>'{settings,stockVisits}')::numeric,10)
         or i.visits/i.weekly<coalesce((p#>>'{settings,stockWeeks}')::numeric,2)
      union all
      select 'appointment',a.id,a.appointment_date,jsonb_build_object('time',to_char(a.start_time,'HH24:MI'))
      from pintart_core.appointments a join pintart_core.clients c on c.id=a.client_id cross join flags f
      where f.appointment and c.consent and a.status in ('Pendente','Confirmado')
        and a.appointment_date between today and today+1 and a.appointment_date+a.start_time > now() at time zone 'America/Sao_Paulo'
      union all
      select 'maintenance',m.id,m.due,jsonb_build_object('due',m.due)
      from maintenance_due m cross join flags f
      where f.maintenance and m.consent and m.due between today-3 and today+7
        and not exists(select 1 from pintart_core.appointments a where a.client_id=m.id and a.status in ('Pendente','Confirmado') and a.appointment_date>=today)
      union all
      select 'birthday',c.id,today,'{}'::jsonb
      from pintart_core.clients c cross join flags f where f.birthday and c.consent
       and extract(month from c.birth_date)=extract(month from today) and extract(day from c.birth_date)=extract(day from today)
      union all
      select 'cashback',c.id,date_trunc('month',today::timestamp)::date,jsonb_build_object('balance',c.cashback)
      from pintart_core.clients c cross join flags f where f.loyalty and c.consent and c.cashback>0
    )
  insert into pintart_private.automation_alerts as a(kind,subject_id,due_on,details,last_seen)
  select kind,subject_id,due_on,details,run_at from candidates
  on conflict(kind,subject_id,due_on) do update
    set details=excluded.details,last_seen=excluded.last_seen,
      status=case when a.status='obsolete' then 'open' else a.status end;
  get diagnostics affected=row_count;
  update pintart_private.automation_alerts set status='obsolete'
    where status='open' and last_seen<run_at;
  -- Generated review tasks are ephemeral; business records and financial
  -- history are never modified or deleted by this automation.
  delete from pintart_private.automation_alerts
    where status<>'open' and last_seen<now()-interval '90 days';
  return affected;
end $$;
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
  execute 'reset role';perform pintart_private.refresh_automation();
  if not exists(select 1 from pintart_private.automation_alerts where kind='stock' and subject_id='fixture12_stock'
    and (details->>'expired')::integer=1 and (details->>'expiring')::integer=2 and (details->>'visits')::integer=20)
   then raise exception 'Expiry/usable stock alert failed';end if;
  execute 'set local role authenticated';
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
