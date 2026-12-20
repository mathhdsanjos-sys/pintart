-- Pix is a manual, bank-reconciled payment flow. Generating a code does not
-- create revenue, nor is a transfer considered received without admin confirmation.
create function pintart_private.net_pix_advance(p jsonb, aid text) returns numeric
language sql immutable set search_path='' as $$
  select coalesce(sum((l->>'amount')::numeric),0) from jsonb_array_elements(p->'ledger') l
  where l->>'pixAdvanceFor'=aid and not exists(
    select 1 from jsonb_array_elements(p->'ledger') k where k->>'pixRefundFor'=l->>'id'
  );
$$;
revoke all on function pintart_private.net_pix_advance(jsonb,text) from public,anon,authenticated;

create function pintart_private.validate_pix_advances(p jsonb, prior jsonb) returns void
language plpgsql set search_path='' as $$
declare l jsonb; old_l jsonb; a jsonb; old_a jsonb; original jsonb;
  amt numeric; today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
  -- Every bank movement is immutable: reversals are separate linked entries.
  for old_l in select value from jsonb_array_elements(coalesce(prior->'ledger','[]'::jsonb))
    where value ? 'pixAdvanceFor' or value ? 'pixRefundFor' loop
    if not exists(select 1 from jsonb_array_elements(p->'ledger') k where k=old_l) then
      raise exception 'Movimento Pix vinculado é imutável; registre estorno.' using errcode='23514';
    end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(p->'ledger') k where k ? 'pixAdvanceFor' group by k->>'pixAdvanceFor' having count(*)>1)
     or exists(select 1 from jsonb_array_elements(p->'ledger') k where k ? 'pixRefundFor' group by k->>'pixRefundFor' having count(*)>1)
     or exists(select 1 from jsonb_array_elements(p->'ledger') k where k ? 'pixBankRef' group by k->>'pixBankRef' having count(*)>1) then
    raise exception 'Sinal, estorno ou referência bancária duplicado.' using errcode='23514';
  end if;

  for l in select value from jsonb_array_elements(p->'ledger') where value ? 'pixAdvanceFor' or value ? 'pixRefundFor' or value ? 'pixBankRef' loop
    if (l ? 'pixAdvanceFor')=(l ? 'pixRefundFor') or l ? 'appointmentId' or l ? 'purchaseId'
      or coalesce(l->>'pixBankRef','') !~ '^[A-Z0-9_-]{8,80}$'
      or l->>'status' is distinct from 'Pago' or l->>'method' is distinct from 'Pix'
      or jsonb_typeof(l->'amount') is distinct from 'number' or not pintart_private.valid_date(l->>'date')
      or (l->>'date')::date>today then raise exception 'Movimento Pix inválido.' using errcode='23514'; end if;
    amt:=(l->>'amount')::numeric;
    if amt<=0 or amt<>round(amt,2) then raise exception 'Valor Pix inválido.' using errcode='23514'; end if;
    select value into old_l from jsonb_array_elements(coalesce(prior->'ledger','[]'::jsonb)) where value->>'id'=l->>'id';
    if l ? 'pixAdvanceFor' then
      select value into a from jsonb_array_elements(p->'appointments') where value->>'id'=l->>'pixAdvanceFor';
      if a is null or l->>'type' is distinct from 'Entrada' or amt>(a->>'price')::numeric
        then raise exception 'Sinal sem atendimento válido ou superior ao preço.' using errcode='23514'; end if;
      if old_l is null then
        select value into old_a from jsonb_array_elements(prior->'appointments') where value->>'id'=a->>'id';
        if old_a is null or old_a->>'status' not in ('Pendente','Confirmado') or a->>'status' not in ('Pendente','Confirmado')
          then raise exception 'Sinal exige atendimento ativo existente.' using errcode='23514'; end if;
      elsif old_l<>l then raise exception 'Não é permitido converter lançamento existente em sinal.' using errcode='23514'; end if;
    else
      select value into original from jsonb_array_elements(p->'ledger') where value->>'id'=l->>'pixRefundFor' and value ? 'pixAdvanceFor';
      if original is null or l->>'type' is distinct from 'Saída' or amt<>(original->>'amount')::numeric
        or (l->>'date')::date<(original->>'date')::date then raise exception 'Estorno Pix deve corresponder ao sinal recebido.' using errcode='23514'; end if;
      if old_l is null then
        select value into old_a from jsonb_array_elements(prior->'appointments') where value->>'id'=original->>'pixAdvanceFor';
        if old_a is null or old_a->>'status' not in ('Pendente','Confirmado') or not exists(
           select 1 from jsonb_array_elements(prior->'ledger') k where k=original)
         then raise exception 'Estorno exige recebimento prévio e atendimento ativo.' using errcode='23514'; end if;
      elsif old_l<>l then raise exception 'Não é permitido converter lançamento existente em estorno.' using errcode='23514'; end if;
    end if;
  end loop;
  for a in select value from jsonb_array_elements(p->'appointments') where value->>'status' in ('Cancelado','No show') loop
    if pintart_private.net_pix_advance(p,a->>'id')>0 then
      raise exception 'Existe sinal recebido. Confira e registre estorno integral antes de cancelar ou marcar falta.' using errcode='23514';
    end if;
  end loop;
end $$;
revoke all on function pintart_private.validate_pix_advances(jsonb,jsonb) from public,anon,authenticated;

create or replace function pintart_private.validate_payload(p jsonb, prior jsonb) returns void
language plpgsql set search_path='' as $$
declare
  k text; r jsonb; l jsonb; old_rec jsonb;
  total integer; distinct_total integer;
  required_arrays text[]:=array['clients','services','appointments','stock','kits','suppliers','ledger','wait','movements','rules','notices','gallery','products','courses','exam','revisions'];
begin
  if jsonb_typeof(p) is distinct from 'object' then
    raise exception 'Estado inválido: objeto obrigatório' using errcode='23514';
  end if;
  foreach k in array required_arrays loop
    if jsonb_typeof(p->k) is distinct from 'array' then raise exception 'Coleção inválida: %',k using errcode='23514'; end if;
    if exists(select 1 from jsonb_array_elements(p->k) x where jsonb_typeof(x) is distinct from 'object' or jsonb_typeof(x->'id') is distinct from 'string' or coalesce(length(x->>'id'),0) not between 1 and 128 or (x->>'id') !~ '^[a-zA-Z0-9_-]+$') then
      raise exception 'Registro sem identificador válido em %',k using errcode='23514';
    end if;
    select count(*),count(distinct x->>'id') into total,distinct_total from jsonb_array_elements(p->k) x;
    if total<>distinct_total then raise exception 'Identificador duplicado em %',k using errcode='23514'; end if;
  end loop;
  if jsonb_typeof(p->'shopping') is distinct from 'object' or jsonb_typeof(p->'settings') is distinct from 'object' then
    raise exception 'Configurações inválidas' using errcode='23514';
  end if;
  if coalesce(p#>>'{settings,start}','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    or coalesce(p#>>'{settings,end}','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    or (p#>>'{settings,start}') >= (p#>>'{settings,end}') then
    raise exception 'Horário do estúdio inválido' using errcode='23514';
  end if;

  for r in select value from jsonb_array_elements(p->'services') loop
    if coalesce(trim(r->>'name'),'')='' or jsonb_typeof(r->'price') is distinct from 'number'
      or jsonb_typeof(r->'duration') is distinct from 'number' or jsonb_typeof(r->'active') is distinct from 'boolean' then
      raise exception 'Serviço inválido' using errcode='23514';
    end if;
    if (r->>'price')::numeric<0 or (r->>'duration')::numeric not between 5 and 1440
      or mod((r->>'duration')::numeric,1)<>0 then raise exception 'Preço ou duração de serviço inválidos' using errcode='23514'; end if;
  end loop;
  for r in select value from jsonb_array_elements(p->'clients') loop
    if coalesce(trim(r->>'name'),'')='' or coalesce(trim(r->>'email'),'')='' or (r->>'email')<>lower(trim(r->>'email'))
      or jsonb_typeof(r->'cashback') is distinct from 'number' or jsonb_typeof(r->'noshow') is distinct from 'number' then raise exception 'Cliente inválida' using errcode='23514'; end if;
    if (r->>'cashback')::numeric<0 or (r->>'noshow')::numeric<0 or mod((r->>'noshow')::numeric,1)<>0 then raise exception 'Fidelidade ou faltas inválidas' using errcode='23514'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(p->'clients') c group by c->>'email' having count(*)>1)
     or exists(select 1 from jsonb_array_elements(p->'clients') c where coalesce(c->>'phone','')<>'' group by c->>'phone' having count(*)>1) then raise exception 'Cliente duplicada' using errcode='23514'; end if;

  for r in select value from jsonb_array_elements(p->'stock') loop
    if coalesce(trim(r->>'name'),'')='' or jsonb_typeof(r->'pack') is distinct from 'number'
      or jsonb_typeof(r->'cost') is distinct from 'number' or jsonb_typeof(r->'sealed') is distinct from 'number'
      or jsonb_typeof(r->'open') is distinct from 'number' or jsonb_typeof(r->'usage') is distinct from 'number'
      or jsonb_typeof(r->'min') is distinct from 'number' then raise exception 'Insumo inválido' using errcode='23514'; end if;
    if (r->>'pack')::numeric<=0 or (r->>'cost')::numeric<0 or (r->>'sealed')::numeric not between 0 and 1000000
      or mod((r->>'sealed')::numeric,1)<>0 or (r->>'open')::numeric not between 0 and (r->>'pack')::numeric
      or (r->>'usage')::numeric<=0 or (r->>'min')::numeric<0 then raise exception 'Saldo ou unidade de estoque inválidos' using errcode='23514'; end if;
  end loop;
  for r in select value from jsonb_array_elements(p->'revisions') loop
    if not pintart_private.valid_date(r->>'date') or jsonb_typeof(r->'price') is distinct from 'number'
      or not exists(select 1 from jsonb_array_elements(p->'services') s where s->>'id'=r->>'service') then raise exception 'Reajuste inválido' using errcode='23514'; end if;
    if (r->>'price')::numeric<0 then raise exception 'Preço de reajuste inválido' using errcode='23514'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(p->'revisions') x group by x->>'service',x->>'date' having count(*)>1) then raise exception 'Data de reajuste duplicada' using errcode='23514'; end if;

  for r in select value from jsonb_array_elements(p->'ledger') loop
    if not pintart_private.valid_date(r->>'date') or jsonb_typeof(r->'amount') is distinct from 'number'
      or coalesce(r->>'type','') not in ('Entrada','Saída') or coalesce(r->>'status','') not in ('Pago','Pendente','A pagar')
      or coalesce(r->>'method','') not in ('Pix','Cartão','Dinheiro','Transferência') then raise exception 'Lançamento financeiro inválido' using errcode='23514'; end if;
    if (r->>'amount')::numeric<0 then raise exception 'Valor financeiro negativo' using errcode='23514'; end if;
    if r ? 'appointmentId' and r ? 'purchaseId' then raise exception 'Lançamento possui duas origens' using errcode='23514'; end if;
    if r ? 'appointmentId' and not exists(select 1 from jsonb_array_elements(p->'appointments') a where a->>'id'=r->>'appointmentId' and a->>'status'='Concluído') then raise exception 'Receita sem atendimento concluído' using errcode='23514'; end if;
    if r ? 'purchaseId' and (r->>'type'<>'Saída' or r->>'status'<>'Pago' or (select count(*) from jsonb_array_elements(p->'movements') m where m->>'type'='Compra' and m->>'purchaseId'=r->>'purchaseId')<>1) then raise exception 'Despesa sem compra correspondente' using errcode='23514'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(p->'ledger') x where x ? 'appointmentId' group by x->>'appointmentId' having count(*)>1)
     or exists(select 1 from jsonb_array_elements(p->'ledger') x where x ? 'purchaseId' group by x->>'purchaseId' having count(*)>1) then raise exception 'Lançamento de origem duplicado' using errcode='23514'; end if;

  for r in select value from jsonb_array_elements(p->'movements') loop
    if not pintart_private.valid_date(r->>'date') or jsonb_typeof(r->'qty') is distinct from 'number'
      or coalesce(r->>'type','') not in ('Compra','Abertura','Baixa','Ajuste')
      or not exists(select 1 from jsonb_array_elements(p->'stock') x where x->>'id'=r->>'product') then raise exception 'Movimentação de estoque inválida' using errcode='23514'; end if;
    if r->>'type'<>'Ajuste' and (r->>'qty')::numeric<=0 then raise exception 'Quantidade de movimentação inválida' using errcode='23514'; end if;
    if r ? 'purchaseId' and (r->>'type'<>'Compra' or (select count(*) from jsonb_array_elements(p->'ledger') m_ledger where m_ledger->>'purchaseId'=r->>'purchaseId')<>1) then raise exception 'Compra sem despesa correspondente' using errcode='23514'; end if;
    if r ? 'appointmentId' and not exists(select 1 from jsonb_array_elements(p->'appointments') a where a->>'id'=r->>'appointmentId' and a->>'status'='Concluído') then raise exception 'Baixa sem atendimento correspondente' using errcode='23514'; end if;
  end loop;
  for r in select value from jsonb_array_elements(p->'appointments') loop
    if not pintart_private.valid_date(r->>'date') or coalesce(r->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
      or jsonb_typeof(r->'duration') is distinct from 'number' or jsonb_typeof(r->'price') is distinct from 'number'
      or jsonb_typeof(r->'extras') is distinct from 'number'
      or coalesce(r->>'status','') not in ('Pendente','Confirmado','Concluído','Cancelado','No show')
      or not exists(select 1 from jsonb_array_elements(p->'clients') c where c->>'id'=r->>'client')
      or not exists(select 1 from jsonb_array_elements(p->'services') s where s->>'id'=r->>'service') then raise exception 'Agendamento inválido' using errcode='23514'; end if;
    if (r->>'duration')::numeric not between 5 and 1440 or mod((r->>'duration')::numeric,1)<>0
      or (r->>'price')::numeric<0 or (r->>'extras')::numeric not between 0 and 10 or mod((r->>'extras')::numeric,1)<>0
      or extract(hour from (r->>'time')::time)*60+extract(minute from (r->>'time')::time)+(r->>'duration')::numeric>1440 then raise exception 'Duração, preço ou reparos inválidos' using errcode='23514'; end if;
    if r->>'status'='Concluído' then
      if jsonb_typeof(r->'cost') is distinct from 'number' or (r->>'cost')::numeric<0
        or not pintart_private.valid_date(r->>'completedAt') or coalesce(r->>'paymentMethod','') not in ('Pix','Cartão','Dinheiro','Transferência') then raise exception 'Conclusão sem recebimento/custo válido' using errcode='23514'; end if;
      select value into l from jsonb_array_elements(p->'ledger') where value->>'appointmentId'=r->>'id';
      if l is null or l->>'type'<>'Entrada' or l->>'status'<>'Pago' or (l->>'amount')::numeric<>(r->>'price')::numeric-pintart_private.net_pix_advance(p,r->>'id')
        or l->>'method'<>r->>'paymentMethod' or l->>'date'<>r->>'completedAt' then raise exception 'Recebimento não corresponde ao atendimento' using errcode='23514'; end if;
    end if;
  end loop;

  -- Horários ativos ocupam intervalos sem interseção. O máximo acumulado
  -- também detecta sobreposição com qualquer intervalo anterior.
  if exists(
    with intervals as (
      select a->>'date' as d, (extract(hour from (a->>'time')::time)*60+extract(minute from (a->>'time')::time))::integer as starts,
        (a->>'duration')::integer as duration,a->>'id' as id
      from jsonb_array_elements(p->'appointments') a where a->>'status' in ('Pendente','Confirmado','Concluído')
    ), checked as (
      select starts,max(starts+duration) over(partition by d order by starts,id rows between unbounded preceding and 1 preceding) as previous_end from intervals
    ) select 1 from checked where starts<previous_end
  ) then raise exception 'Conflito de agenda: horários sobrepostos' using errcode='23514'; end if;

  -- Histórico de atendimento e movimentos financeiros de origem não pode
  -- simplesmente desaparecer ou ser reaberto por manipulação direta do JSON.
  for old_rec in select value from jsonb_array_elements(coalesce(prior->'appointments','[]'::jsonb)) loop
    select value into r from jsonb_array_elements(p->'appointments') where value->>'id'=old_rec->>'id';
    if r is null then raise exception 'Atendimento não pode ser excluído: cancele-o' using errcode='23514'; end if;
    if old_rec->>'status' in ('Concluído','Cancelado','No show') and r<>old_rec then raise exception 'Atendimento encerrado é imutável' using errcode='23514'; end if;
    if (r - array['status','cost','completedAt','paymentMethod'])<>(old_rec - array['status','cost','completedAt','paymentMethod']) then raise exception 'Não é permitido substituir os dados originais do agendamento' using errcode='23514'; end if;
  end loop;
  for old_rec in select value from jsonb_array_elements(coalesce(prior->'ledger','[]'::jsonb)) where value ? 'appointmentId' or value ? 'purchaseId' loop
    if not exists(select 1 from jsonb_array_elements(p->'ledger') x where x=old_rec) then raise exception 'Lançamento vinculado é imutável' using errcode='23514'; end if;
  end loop;
  for old_rec in select value from jsonb_array_elements(coalesce(prior->'movements','[]'::jsonb)) loop
    if not exists(select 1 from jsonb_array_elements(p->'movements') x where x=old_rec) then raise exception 'Movimentação de estoque registrada é imutável' using errcode='23514'; end if;
  end loop;
end;
$$;
revoke all on function pintart_private.validate_payload(jsonb,jsonb) from public,anon,authenticated;

-- All direct administrative writes pass through the additional validation.
create function pintart_private.validate_pix_write() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if (select auth.uid()) is null or not (select pintart_private.is_admin()) then raise exception 'Acesso negado' using errcode='42501'; end if;
  perform pintart_private.validate_pix_advances(new.payload,old.payload);
  return new;
end $$;
revoke all on function pintart_private.validate_pix_write() from public,anon,authenticated;
create trigger pintart_pix_validate_before_update before update on public.pintart_state
for each row execute function pintart_private.validate_pix_write();

-- Typed private relation connects actual cash entries, the appointment, and
-- bank reference. The existing canonical ledger remains the single cash source.
create table pintart_core.pix_movements(
  ledger_id text primary key references pintart_core.ledger_entries(id) deferrable initially deferred,
  appointment_id text not null references pintart_core.appointments(id) deferrable initially deferred,
  movement_type text not null check(movement_type in ('advance','refund')),
  bank_reference text not null unique check(bank_reference ~ '^[A-Z0-9_-]{8,80}$'),
  amount numeric not null check(amount>0 and amount=round(amount,2)),
  original_ledger_id text unique references pintart_core.pix_movements(ledger_id) deferrable initially deferred,
  check((movement_type='refund')=(original_ledger_id is not null))
);
create unique index pix_single_advance_idx on pintart_core.pix_movements(appointment_id) where movement_type='advance';
create index pix_appointment_idx on pintart_core.pix_movements(appointment_id);
alter table pintart_core.pix_movements enable row level security;
revoke all on table pintart_core.pix_movements from public,anon,authenticated;
create function pintart_core.sync_pix_movements() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if (select auth.uid()) is null or not (select pintart_private.is_admin()) then raise exception 'Acesso negado' using errcode='42501'; end if;
  insert into pintart_core.pix_movements(ledger_id,appointment_id,movement_type,bank_reference,amount,original_ledger_id)
    select l->>'id',l->>'pixAdvanceFor','advance',l->>'pixBankRef',(l->>'amount')::numeric,null
    from jsonb_array_elements(new.payload->'ledger') l where l ? 'pixAdvanceFor'
    on conflict(ledger_id) do nothing;
  insert into pintart_core.pix_movements(ledger_id,appointment_id,movement_type,bank_reference,amount,original_ledger_id)
    select r->>'id',l->>'pixAdvanceFor','refund',r->>'pixBankRef',(r->>'amount')::numeric,r->>'pixRefundFor'
    from jsonb_array_elements(new.payload->'ledger') r
    join jsonb_array_elements(new.payload->'ledger') l on l->>'id'=r->>'pixRefundFor'
    where r ? 'pixRefundFor' on conflict(ledger_id) do nothing;
  return new;
end $$;
revoke all on function pintart_core.sync_pix_movements() from public,anon,authenticated;
create trigger pintart_sync_pix_after_update after update on public.pintart_state
for each row execute function pintart_core.sync_pix_movements();

-- The original stored state is unchanged and must satisfy the new constraints.
select pintart_private.validate_pix_advances(payload,payload) from public.pintart_state where id=1;

-- Real write path fixtures, rolled back along with all generated ledger and audit data.
do $test$
declare p jsonb; v integer; aid uuid; today date:=(now() at time zone 'America/Sao_Paulo')::date;
  a1 jsonb; a2 jsonb; l1 jsonb; l2 jsonb; refund jsonb; draft jsonb;
begin
  select payload,version into strict p,v from public.pintart_state where id=1;
  select user_id into strict aid from pintart_private.admins limit 1;
  a1:=jsonb_build_object('id','pix_fixture_appt1','client','pix_fixture_client','service','pix_fixture_service','date',today+1,'time','09:00','duration',60,'price',100,'status','Confirmado','extras',0);
  a2:=a1||'{"id":"pix_fixture_appt2","time":"11:00"}'::jsonb;
  l1:=jsonb_build_object('id','pix_fixture_advance1','date',today,'type','Entrada','status','Pago','method','Pix','amount',25,'pixAdvanceFor','pix_fixture_appt1','pixBankRef','FIXTUREPIX0001');
  l2:=l1||'{"id":"pix_fixture_advance2","pixAdvanceFor":"pix_fixture_appt2","pixBankRef":"FIXTUREPIX0002"}'::jsonb;
  refund:=jsonb_build_object('id','pix_fixture_refund','date',today,'type','Saída','status','Pago','method','Pix','amount',25,'pixRefundFor','pix_fixture_advance2','pixBankRef','FIXTUREREFUND0002');
  begin
    p:=p||jsonb_build_object('clients',(p->'clients')||'[{"id":"pix_fixture_client","name":"Fixture","email":"pix-fixture@example.invalid","cashback":0,"noshow":0,"consent":false}]'::jsonb,
      'services',(p->'services')||'[{"id":"pix_fixture_service","name":"Fixture","price":100,"duration":60,"active":true}]'::jsonb,
      'appointments',(p->'appointments')||jsonb_build_array(a1,a2));
    perform set_config('request.jwt.claims',jsonb_build_object('sub',aid,'role','authenticated','aal','aal2')::text,true);
    update public.pintart_state set payload=p,version=v+1 where id=1;
    set constraints all immediate;
    p:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(l1,l2));
    update public.pintart_state set payload=p,version=v+2 where id=1;
    if (select count(*) from pintart_core.pix_movements where appointment_id in ('pix_fixture_appt1','pix_fixture_appt2'))<>2 then raise exception 'Fixture: missing Pix projection'; end if;
    begin
      draft:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array(l1||'{"id":"pix_fixture_duplicate"}'::jsonb));
      update public.pintart_state set payload=draft,version=v+3 where id=1;
      raise exception 'Fixture: duplicate accepted';
    exception when check_violation then null; end;
    begin
      draft:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'=a2->>'id' then x||'{"status":"Cancelado"}'::jsonb else x end) from jsonb_array_elements(p->'appointments') x));
      update public.pintart_state set payload=draft,version=v+3 where id=1;
      raise exception 'Fixture: cancellation with received advance accepted';
    exception when check_violation then null; end;
    draft:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'=a1->>'id' then x||jsonb_build_object('status','Concluído','completedAt',today,'cost',0,'paymentMethod','Pix') else x end) from jsonb_array_elements(p->'appointments') x));
    draft:=jsonb_set(draft,'{ledger}',(draft->'ledger')||jsonb_build_array(jsonb_build_object('id','pix_fixture_receipt','date',today,'type','Entrada','status','Pago','method','Pix','amount',100,'appointmentId','pix_fixture_appt1')));
    begin
      update public.pintart_state set payload=draft,version=v+3 where id=1;
      raise exception 'Fixture: double receipt accepted';
    exception when check_violation then null; end;
    draft:=jsonb_set(draft,'{ledger}',(select jsonb_agg(case when x->>'id'='pix_fixture_receipt' then x||'{"amount":75}'::jsonb else x end) from jsonb_array_elements(draft->'ledger') x));
    update public.pintart_state set payload=draft,version=v+3 where id=1;
    if (select amount from pintart_core.ledger_entries where id='pix_fixture_receipt')<>75 then raise exception 'Fixture: balance not projected'; end if;
    p:=jsonb_set(draft,'{ledger}',(draft->'ledger')||jsonb_build_array(refund));
    update public.pintart_state set payload=p,version=v+4 where id=1;
    p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when x->>'id'=a2->>'id' then x||'{"status":"Cancelado"}'::jsonb else x end) from jsonb_array_elements(p->'appointments') x));
    update public.pintart_state set payload=p,version=v+5 where id=1;
    if not exists(select 1 from pintart_core.pix_movements where ledger_id='pix_fixture_refund' and movement_type='refund') then raise exception 'Fixture: refund projection missing'; end if;
    raise exception using errcode='P7777',message='rollback Pix fixtures';
  exception when sqlstate 'P7777' then null; end;
  if (select version from public.pintart_state where id=1)<>v or exists(select 1 from pintart_core.pix_movements where ledger_id like 'pix_fixture_%')
    then raise exception 'Fixture rollback failed'; end if;
end $test$;
