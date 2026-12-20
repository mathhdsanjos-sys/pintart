-- Stage 11: build lookup maps once per validated document. All original
-- integrity rules remain in effect; no table or external API grants change.
create function pintart_private.record_lookup(records jsonb, key_name text) returns jsonb
language sql immutable set search_path='' as $$
 select coalesce(jsonb_object_agg(x->>key_name,x),'{}'::jsonb)
 from jsonb_array_elements(records) x where x->>key_name is not null
$$;
revoke all on function pintart_private.record_lookup(jsonb,text) from public,anon,authenticated,service_role;

-- Compute net bank-confirmed advances in one pass instead of rescanning
-- every ledger entry for every appointment. Pix validation still checks
-- uniqueness, original movement, amount, and refund exactly as before.
create function pintart_private.net_pix_lookup(p jsonb) returns jsonb
language sql immutable set search_path='' as $$
 with ledger as materialized (select x from jsonb_array_elements(p->'ledger') x),
 net as (
  select a.x->>'pixAdvanceFor' aid,sum((a.x->>'amount')::numeric) amount
  from ledger a
  where a.x->>'pixAdvanceFor' is not null and not exists(
    select 1 from ledger r where r.x->>'pixRefundFor'=a.x->>'id')
  group by a.x->>'pixAdvanceFor'
 )
 select coalesce(jsonb_object_agg(aid,amount),'{}'::jsonb) from net
$$;
revoke all on function pintart_private.net_pix_lookup(jsonb) from public,anon,authenticated,service_role;

create or replace function pintart_private.validate_payload(p jsonb, prior jsonb) returns void
language plpgsql set search_path='' as $$
declare
  k text; r jsonb; l jsonb; old_rec jsonb;
  total integer; distinct_total integer;
  services_by_id jsonb; clients_by_id jsonb; stock_by_id jsonb; appointments_by_id jsonb;
  ledger_by_id jsonb; movements_by_id jsonb; ledger_by_appointment jsonb; net_pix jsonb;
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
  services_by_id:=pintart_private.record_lookup(p->'services','id');
  clients_by_id:=pintart_private.record_lookup(p->'clients','id');
  stock_by_id:=pintart_private.record_lookup(p->'stock','id');
  appointments_by_id:=pintart_private.record_lookup(p->'appointments','id');
  ledger_by_id:=pintart_private.record_lookup(p->'ledger','id');
  movements_by_id:=pintart_private.record_lookup(p->'movements','id');
  ledger_by_appointment:=pintart_private.record_lookup(p->'ledger','appointmentId');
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
      or not coalesce(services_by_id ? (r->>'service'),false) then raise exception 'Reajuste inválido' using errcode='23514'; end if;
    if (r->>'price')::numeric<0 then raise exception 'Preço de reajuste inválido' using errcode='23514'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(p->'revisions') x group by x->>'service',x->>'date' having count(*)>1) then raise exception 'Data de reajuste duplicada' using errcode='23514'; end if;

  for r in select value from jsonb_array_elements(p->'ledger') loop
    if not pintart_private.valid_date(r->>'date') or jsonb_typeof(r->'amount') is distinct from 'number'
      or coalesce(r->>'type','') not in ('Entrada','Saída') or coalesce(r->>'status','') not in ('Pago','Pendente','A pagar')
      or coalesce(r->>'method','') not in ('Pix','Cartão','Dinheiro','Transferência','Cashback') then raise exception 'Lançamento financeiro inválido' using errcode='23514'; end if;
    if (r->>'amount')::numeric<0 then raise exception 'Valor financeiro negativo' using errcode='23514'; end if;
    if r->>'method'='Cashback' and (not (r ? 'appointmentId') or (r->>'amount')::numeric<>0) then
      raise exception 'Cashback integral não é pagamento em dinheiro' using errcode='23514'; end if;
    if r ? 'appointmentId' and r ? 'purchaseId' then raise exception 'Lançamento possui duas origens' using errcode='23514'; end if;
    if r ? 'appointmentId' and (appointments_by_id->(r->>'appointmentId')->>'status') is distinct from 'Concluído' then raise exception 'Receita sem atendimento concluído' using errcode='23514'; end if;
    if r ? 'purchaseId' and (r->>'type'<>'Saída' or r->>'status'<>'Pago' or (select count(*) from jsonb_array_elements(p->'movements') m where m->>'type'='Compra' and m->>'purchaseId'=r->>'purchaseId')<>1) then raise exception 'Despesa sem compra correspondente' using errcode='23514'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(p->'ledger') x where x ? 'appointmentId' group by x->>'appointmentId' having count(*)>1)
     or exists(select 1 from jsonb_array_elements(p->'ledger') x where x ? 'purchaseId' group by x->>'purchaseId' having count(*)>1) then raise exception 'Lançamento de origem duplicado' using errcode='23514'; end if;

  net_pix:=pintart_private.net_pix_lookup(p);
  for r in select value from jsonb_array_elements(p->'movements') loop
    if not pintart_private.valid_date(r->>'date') or jsonb_typeof(r->'qty') is distinct from 'number'
      or coalesce(r->>'type','') not in ('Compra','Abertura','Baixa','Ajuste')
      or not coalesce(stock_by_id ? (r->>'product'),false) then raise exception 'Movimentação de estoque inválida' using errcode='23514'; end if;
    if r->>'type'<>'Ajuste' and (r->>'qty')::numeric<=0 then raise exception 'Quantidade de movimentação inválida' using errcode='23514'; end if;
    if r ? 'purchaseId' and (r->>'type'<>'Compra' or (select count(*) from jsonb_array_elements(p->'ledger') m_ledger where m_ledger->>'purchaseId'=r->>'purchaseId')<>1) then raise exception 'Compra sem despesa correspondente' using errcode='23514'; end if;
    if r ? 'appointmentId' and (appointments_by_id->(r->>'appointmentId')->>'status') is distinct from 'Concluído' then raise exception 'Baixa sem atendimento correspondente' using errcode='23514'; end if;
  end loop;
  for r in select value from jsonb_array_elements(p->'appointments') loop
    if not pintart_private.valid_date(r->>'date') or coalesce(r->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
      or jsonb_typeof(r->'duration') is distinct from 'number' or jsonb_typeof(r->'price') is distinct from 'number'
      or jsonb_typeof(r->'extras') is distinct from 'number'
      or coalesce(r->>'status','') not in ('Pendente','Confirmado','Concluído','Cancelado','No show')
      or not coalesce(clients_by_id ? (r->>'client'),false)
      or not coalesce(services_by_id ? (r->>'service'),false) then raise exception 'Agendamento inválido' using errcode='23514'; end if;
    if (r->>'duration')::numeric not between 5 and 1440 or mod((r->>'duration')::numeric,1)<>0
      or (r->>'price')::numeric<0 or (r->>'extras')::numeric not between 0 and 10 or mod((r->>'extras')::numeric,1)<>0
      or extract(hour from (r->>'time')::time)*60+extract(minute from (r->>'time')::time)+(r->>'duration')::numeric>1440 then raise exception 'Duração, preço ou reparos inválidos' using errcode='23514'; end if;
    if r->>'status'='Concluído' then
      if jsonb_typeof(r->'cost') is distinct from 'number' or (r->>'cost')::numeric<0
        or not pintart_private.valid_date(r->>'completedAt') or coalesce(r->>'paymentMethod','') not in ('Pix','Cartão','Dinheiro','Transferência','Cashback') then raise exception 'Conclusão sem recebimento/custo válido' using errcode='23514'; end if;
      if r->>'paymentMethod'='Cashback' and (pintart_private.cashback_discount(r)<=0
        or pintart_private.cashback_discount(r)<>(r->>'price')::numeric
        or coalesce((net_pix->>(r->>'id'))::numeric,0)<>0) then
        raise exception 'Quitação integral em cashback inválida' using errcode='23514'; end if;
      if pintart_private.cashback_discount(r)>0 and pintart_private.cashback_discount(r)=(r->>'price')::numeric
        and r->>'paymentMethod'<>'Cashback' then raise exception 'Identifique a quitação integral como Cashback' using errcode='23514'; end if;
      l:=ledger_by_appointment->(r->>'id');
      if l is null or l->>'type'<>'Entrada' or l->>'status'<>'Pago' or (l->>'amount')::numeric<>(r->>'price')::numeric-pintart_private.cashback_discount(r)-coalesce((net_pix->>(r->>'id'))::numeric,0)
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
    r:=appointments_by_id->(old_rec->>'id');
    if r is null then raise exception 'Atendimento não pode ser excluído: cancele-o' using errcode='23514'; end if;
    if old_rec->>'status' in ('Concluído','Cancelado','No show') and r<>old_rec then raise exception 'Atendimento encerrado é imutável' using errcode='23514'; end if;
    if (r - array['status','cost','completedAt','paymentMethod'])<>(old_rec - array['status','cost','completedAt','paymentMethod']) then
      if not (
        not (old_rec ? 'cashbackDiscount') and (r - 'cashbackDiscount')=old_rec
        and old_rec->>'status' in ('Pendente','Confirmado')
        and exists(select 1 from pintart_private.cashback_requests cr
          where cr.appointment_id=old_rec->>'id' and cr.client_id=old_rec->>'client'
            and cr.status='Aprovado' and cr.applied_version=(select version+1 from public.pintart_state where id=1)
            and cr.decided_by=(select auth.uid()) and cr.amount=pintart_private.cashback_discount(r))
      ) and ((r - array['date','time'])<>(old_rec - array['date','time'])
        or old_rec->>'status' not in ('Pendente','Confirmado')
        or not exists(select 1 from pintart_private.portal_changes ch
          where ch.appointment_id=old_rec->>'id' and ch.kind='reschedule' and ch.status='Aprovado'
            and ch.applied_version=(select version+1 from public.pintart_state where id=1)
            and ch.decided_by=(select auth.uid())
            and ch.old_date=(old_rec->>'date')::date and ch.old_time=(old_rec->>'time')::time
            and ch.new_date=(r->>'date')::date and ch.new_time=(r->>'time')::time))
      then raise exception 'Não é permitido substituir os dados originais do agendamento' using errcode='23514'; end if;
    end if;
  end loop;
  for old_rec in select value from jsonb_array_elements(coalesce(prior->'ledger','[]'::jsonb)) where value ? 'appointmentId' or value ? 'purchaseId' loop
    if (ledger_by_id->(old_rec->>'id')) is distinct from old_rec then raise exception 'Lançamento vinculado é imutável' using errcode='23514'; end if;
  end loop;
  for old_rec in select value from jsonb_array_elements(coalesce(prior->'movements','[]'::jsonb)) loop
    if (movements_by_id->(old_rec->>'id')) is distinct from old_rec then raise exception 'Movimentação de estoque registrada é imutável' using errcode='23514'; end if;
  end loop;
end;
$$;
create or replace function pintart_private.validate_pix_advances(p jsonb, prior jsonb) returns void
language plpgsql set search_path='' as $$
declare l jsonb; old_l jsonb; a jsonb; old_a jsonb; original jsonb;
  ledger_by_id jsonb; prior_ledger jsonb; appointments_by_id jsonb; prior_appointments jsonb; net_pix jsonb;
  amt numeric; today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
  ledger_by_id:=pintart_private.record_lookup(p->'ledger','id');
  prior_ledger:=pintart_private.record_lookup(prior->'ledger','id');
  appointments_by_id:=pintart_private.record_lookup(p->'appointments','id');
  prior_appointments:=pintart_private.record_lookup(prior->'appointments','id');
  -- Every bank movement is immutable: reversals are separate linked entries.
  for old_l in select value from jsonb_array_elements(coalesce(prior->'ledger','[]'::jsonb))
    where value ? 'pixAdvanceFor' or value ? 'pixRefundFor' loop
    if (ledger_by_id->(old_l->>'id')) is distinct from old_l then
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
    old_l:=prior_ledger->(l->>'id');
    if l ? 'pixAdvanceFor' then
      a:=appointments_by_id->(l->>'pixAdvanceFor');
      if a is null or l->>'type' is distinct from 'Entrada' or amt>(a->>'price')::numeric
        then raise exception 'Sinal sem atendimento válido ou superior ao preço.' using errcode='23514'; end if;
      if old_l is null then
        old_a:=prior_appointments->(a->>'id');
        if old_a is null or old_a->>'status' not in ('Pendente','Confirmado') or a->>'status' not in ('Pendente','Confirmado')
          then raise exception 'Sinal exige atendimento ativo existente.' using errcode='23514'; end if;
      elsif old_l<>l then raise exception 'Não é permitido converter lançamento existente em sinal.' using errcode='23514'; end if;
    else
      original:=ledger_by_id->(l->>'pixRefundFor');
      if not coalesce(original ? 'pixAdvanceFor',false) then original:=null;end if;
      if original is null or l->>'type' is distinct from 'Saída' or amt<>(original->>'amount')::numeric
        or (l->>'date')::date<(original->>'date')::date then raise exception 'Estorno Pix deve corresponder ao sinal recebido.' using errcode='23514'; end if;
      if old_l is null then
        old_a:=prior_appointments->(original->>'pixAdvanceFor');
        if old_a is null or old_a->>'status' not in ('Pendente','Confirmado') or (prior_ledger->(original->>'id')) is distinct from original
         then raise exception 'Estorno exige recebimento prévio e atendimento ativo.' using errcode='23514'; end if;
      elsif old_l<>l then raise exception 'Não é permitido converter lançamento existente em estorno.' using errcode='23514'; end if;
    end if;
  end loop;
  net_pix:=pintart_private.net_pix_lookup(p);
  for a in select value from jsonb_array_elements(p->'appointments') where value->>'status' in ('Cancelado','No show') loop
    if coalesce((net_pix->>(a->>'id'))::numeric,0)>0 then
      raise exception 'Existe sinal recebido. Confira e registre estorno integral antes de cancelar ou marcar falta.' using errcode='23514';
    end if;
  end loop;
end $$;
create or replace function pintart_private.validate_signal_transition(p jsonb, prior jsonb) returns void
language plpgsql security definer set search_path='' as $$
declare a jsonb; old_a jsonb; required numeric; net_pix jsonb; old_appointments jsonb;
begin
  if (select auth.uid()) is null or not (select pintart_private.is_admin()) then raise exception 'Acesso negado' using errcode='42501'; end if;
  perform pintart_private.validate_pix_advances(p,prior);
  net_pix:=pintart_private.net_pix_lookup(p);
  old_appointments:=pintart_private.record_lookup(prior->'appointments','id');
  for a in select value from jsonb_array_elements(p->'appointments') where value ? 'portalSignalRequired' loop
    if jsonb_typeof(a->'portalSignalRequired') is distinct from 'number' then raise exception 'Sinal exigido inválido' using errcode='23514'; end if;
    required:=(a->>'portalSignalRequired')::numeric;
    if required<=0 or required>(a->>'price')::numeric or required<>round(required,2) then raise exception 'Sinal exigido inválido' using errcode='23514'; end if;
    old_a:=old_appointments->(a->>'id');
    if (a->>'status'='Confirmado' and (old_a->>'status') is distinct from 'Confirmado'
        or a->>'status'='Concluído')
       and coalesce((net_pix->>(a->>'id'))::numeric,0)<required then
      raise exception 'Confirme o recebimento do sinal exigido antes de confirmar ou concluir.' using errcode='23514';
    end if;
  end loop;
  return;
end $$;
create or replace function pintart_private.validate_cashback_transition(p jsonb, prior jsonb) returns void
language plpgsql security definer set search_path='' as $$
declare a jsonb; old_a jsonb; c jsonb; old_c jsonb; disc numeric; net numeric; delta numeric; pct numeric:=0;
 old_appointments jsonb; old_clients jsonb; net_pix jsonb; client_deltas jsonb;
begin
 if (select auth.uid()) is null or not (select pintart_private.is_admin()) then raise exception 'Acesso negado' using errcode='42501'; end if;
 if p#>'{settings,loyalty}'='true'::jsonb then
   pct:=coalesce((p#>>'{settings,cashback}')::numeric,0);
   if pct not between 0 and 100 then raise exception 'Percentual de cashback inválido' using errcode='23514'; end if;
 end if;
 old_appointments:=pintart_private.record_lookup(prior->'appointments','id');
 old_clients:=pintart_private.record_lookup(prior->'clients','id');
 net_pix:=pintart_private.net_pix_lookup(p);
 for a in select value from jsonb_array_elements(p->'appointments') loop
   disc:=pintart_private.cashback_discount(a);
   if a ? 'cashbackDiscount' and (jsonb_typeof(a->'cashbackDiscount') is distinct from 'number' or disc<=0 or disc<>round(disc,2)) then
     raise exception 'Desconto de cashback inválido' using errcode='23514'; end if;
   net:=(a->>'price')::numeric-disc;
   if net<0 or net<greatest(coalesce((net_pix->>(a->>'id'))::numeric,0),coalesce((a->>'portalSignalRequired')::numeric,0)) then
     raise exception 'Desconto, sinal e saldo incompatíveis' using errcode='23514'; end if;
   old_a:=old_appointments->(a->>'id');
   if disc>0 and old_a is null then raise exception 'Desconto exige atendimento existente' using errcode='23514'; end if;
 end loop;
 -- Aggregate the same three transition effects per client without nested scans.
 select coalesce(jsonb_object_agg(client_id,delta_sum),'{}'::jsonb) into client_deltas
 from (
   select x->>'client' client_id,sum(
     case when pintart_private.cashback_discount(x)>0 and not coalesce((old_appointments->(x->>'id')) ? 'cashbackDiscount',false)
       then -pintart_private.cashback_discount(x) else 0 end
     + case when x->>'status' in ('Cancelado','No show') and (old_appointments->(x->>'id')->>'status') in ('Pendente','Confirmado')
       then pintart_private.cashback_discount(x) else 0 end
     + case when x->>'status'='Concluído' and (old_appointments->(x->>'id')->>'status') is distinct from 'Concluído'
       then round(((x->>'price')::numeric-pintart_private.cashback_discount(x))*pct/100,2) else 0 end
   ) delta_sum
   from jsonb_array_elements(p->'appointments') x group by x->>'client'
 ) t;
 for c in select value from jsonb_array_elements(p->'clients') loop
   old_c:=old_clients->(c->>'id');
   if old_c is null then continue; end if;
   delta:=coalesce((client_deltas->>(c->>'id'))::numeric,0);
   if (c->>'cashback')::numeric<> (case when delta=0 then (old_c->>'cashback')::numeric else round((old_c->>'cashback')::numeric+delta,2) end) then
      raise exception 'Saldo de cashback não corresponde a resgates, devoluções e créditos do atendimento.' using errcode='23514'; end if;
 end loop;
 return;
end $$;
-- Re-run the cutover's transaction-rollback and permission regression fixtures.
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
