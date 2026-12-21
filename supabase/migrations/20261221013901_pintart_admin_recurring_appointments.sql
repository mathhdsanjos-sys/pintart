-- Atomic, audited approval of administrative recurrence moves.
create table pintart_private.recurring_moves(
 id uuid primary key default gen_random_uuid(),
 sequence_id text not null,
 plan_id text not null,
 appointment_id text not null,
 old_date date not null,
 old_time time not null,
 new_date date not null,
 new_time time not null,
 actor uuid not null,
 applied_version integer not null,
 approved_at timestamptz not null default now(),
 unique(appointment_id,applied_version)
);
alter table pintart_private.recurring_moves enable row level security;
revoke all on pintart_private.recurring_moves from public,anon,authenticated;
CREATE OR REPLACE FUNCTION pintart_private.validate_payload(p jsonb, prior jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
        or (not exists(select 1 from pintart_private.portal_changes ch
          where ch.appointment_id=old_rec->>'id' and ch.kind='reschedule' and ch.status='Aprovado'
            and ch.applied_version=(select version+1 from public.pintart_state where id=1)
            and ch.decided_by=(select auth.uid())
            and ch.old_date=(old_rec->>'date')::date and ch.old_time=(old_rec->>'time')::time
            and ch.new_date=(r->>'date')::date and ch.new_time=(r->>'time')::time)
          and not exists(select 1 from pintart_private.recurring_moves m
           where m.appointment_id=old_rec->>'id' and m.sequence_id=old_rec->>'recurrenceId'
            and m.applied_version=(select version+1 from public.pintart_state where id=1)
            and m.actor=(select auth.uid())
            and m.old_date=(old_rec->>'date')::date and m.old_time=(old_rec->>'time')::time
            and m.new_date=(r->>'date')::date and m.new_time=(r->>'time')::time)))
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
$function$
;


create function pintart_private.validate_recurring_metadata(p jsonb,prior jsonb) returns void
language plpgsql stable set search_path='' as $$
declare q jsonb; k text; seqs jsonb:=coalesce(p->'recurrences','[]'::jsonb); plans jsonb:=coalesce(p->'recurrencePlans','[]'::jsonb);
begin
 if jsonb_typeof(seqs) is distinct from 'array' or jsonb_typeof(plans) is distinct from 'array' or jsonb_typeof(coalesce(p->'notificationReads','{}'::jsonb)) is distinct from 'object' then raise exception 'Metadados da agenda inválidos.' using errcode='23514';end if;
 if jsonb_array_length(seqs)>10000 or jsonb_array_length(plans)>10000 or octet_length(coalesce(p->'notificationReads','{}'::jsonb)::text)>250000 then raise exception 'Volume de metadados excedido.' using errcode='23514';end if;
 if exists(select 1 from jsonb_array_elements(seqs) s group by s->>'id' having count(*)>1) or exists(select 1 from jsonb_array_elements(plans) s group by s->>'sequenceId' having count(*)>1) then raise exception 'Sequência ou proposta duplicada.' using errcode='23514';end if;
 for q in select value from jsonb_array_elements(seqs) loop
  if coalesce(q->>'id','')!~ '^[a-zA-Z0-9_-]{1,128}$' or not exists(select 1 from jsonb_array_elements(p->'clients') c where c->>'id'=q->>'client') or not exists(select 1 from jsonb_array_elements(p->'services') s where s->>'id'=q->>'service')
    or not pintart_private.valid_date(q->>'start') or not pintart_private.valid_date(q->>'end') or q->>'start'>q->>'end'
    or coalesce(q->>'weekday','')!~ '^[0-6]$' or coalesce(q->>'frequency','')!~ '^([1-9]|1[0-2])$' or coalesce(q->>'time','')!~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
  then raise exception 'Recorrência inválida.' using errcode='23514';end if;
 end loop;
 if exists(select 1 from jsonb_array_elements(p->'appointments') a where a ? 'recurrenceId' and not exists(select 1 from jsonb_array_elements(seqs) s where s->>'id'=a->>'recurrenceId' and s->>'client'=a->>'client' and s->>'service'=a->>'service')) then raise exception 'Atendimento sem sequência compatível.' using errcode='23514';end if;
 for q in select value from jsonb_array_elements(plans) loop
  if coalesce(q->>'id','')!~ '^[a-zA-Z0-9_-]{1,128}$' or not exists(select 1 from jsonb_array_elements(seqs) s where s->>'id'=q->>'sequenceId')
  then raise exception 'Proposta inválida.' using errcode='23514';end if;
  foreach k in array array['moves','add','cancel'] loop
   if jsonb_typeof(q->k) is distinct from 'array' or jsonb_array_length(q->k)>270 then raise exception 'Proposta inválida.' using errcode='23514';end if;
  end loop;
 end loop;
end $$;
revoke all on function pintart_private.validate_recurring_metadata(jsonb,jsonb) from public,anon,authenticated;

create function pintart_private.recurring_approve(plan_id text,expected_version integer) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor_id uuid:=auth.uid(); p jsonb; v integer; plan jsonb; seq jsonb; meta jsonb; r jsonb; a jsonb; aid text; new_d date; new_t time;
 ids text[]:='{}'; sid text; atnow timestamp:=now() at time zone 'America/Sao_Paulo'; start_t time; end_t time;
begin
 if actor_id is null or not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
 perform 1 from pintart_private.state_head where id=1 for update;
 select version,payload into strict v,p from public.pintart_state where id=1;
 if v is distinct from expected_version then raise exception 'Painel desatualizado. Recarregue antes de confirmar.' using errcode='40001';end if;
 select value into plan from jsonb_array_elements(coalesce(p->'recurrencePlans','[]'::jsonb)) where value->>'id'=plan_id;
 if not found then raise exception 'Proposta não encontrada.' using errcode='22023';end if;
 sid:=plan->>'sequenceId';
 select value into seq from jsonb_array_elements(coalesce(p->'recurrences','[]'::jsonb)) where value->>'id'=sid;
 if not found or coalesce(seq->>'endedAt','')<>'' then raise exception 'Sequência encerrada ou inexistente.' using errcode='22023';end if;
 start_t:=(p#>>'{settings,start}')::time; end_t:=(p#>>'{settings,end}')::time;
 for r in select value from jsonb_array_elements(plan->'moves') loop
  aid:=r->>'appointmentId';if aid is null or aid=any(ids) then raise exception 'Atendimento duplicado na proposta.' using errcode='22023';end if;
  ids:=array_append(ids,aid);
  select value into a from jsonb_array_elements(p->'appointments') where value->>'id'=aid;
  if not found or a->>'recurrenceId' is distinct from sid or a->>'status' not in ('Pendente','Confirmado') or (a->>'date')::date+(a->>'time')::time<=atnow
    or a->>'date' is distinct from r->>'oldDate' or a->>'time' is distinct from r->>'oldTime'
    or exists(select 1 from pintart_private.portal_changes ch where ch.appointment_id=aid and ch.status='Solicitado')
  then raise exception 'Atendimento original alterado, iniciado ou com pedido da cliente pendente.' using errcode='22023';end if;
  if not pintart_private.valid_date(r->>'newDate') or coalesce(r->>'newTime','')!~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Nova data inválida.' using errcode='22023';end if;
  new_d:=(r->>'newDate')::date;new_t:=(r->>'newTime')::time;
  if new_d+new_t<=atnow or new_t<start_t or new_d+new_t+(a->>'duration')::integer*interval '1 minute'>new_d+end_t then raise exception 'Novo horário fora da disponibilidade.' using errcode='22023';end if;
  insert into pintart_private.recurring_moves(sequence_id,plan_id,appointment_id,old_date,old_time,new_date,new_time,actor,applied_version)
  values(sid,plan_id,aid,(a->>'date')::date,(a->>'time')::time,new_d,new_t,actor_id,v+1);
  p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=aid then j||jsonb_build_object('date',r->>'newDate','time',r->>'newTime','status','Confirmado') else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality items(j,ord)));
 end loop;
 for aid in select value from jsonb_array_elements_text(plan->'cancel') loop
  if aid=any(ids) then raise exception 'Atendimento repetido na proposta.' using errcode='22023';end if;ids:=array_append(ids,aid);
  select value into a from jsonb_array_elements(p->'appointments') where value->>'id'=aid;
  if not found or a->>'recurrenceId' is distinct from sid or a->>'status' not in ('Pendente','Confirmado') or (a->>'date')::date+(a->>'time')::time<=atnow
   or pintart_private.net_pix_advance(p,aid)>0 or pintart_private.cashback_discount(a)>0
   or exists(select 1 from pintart_private.portal_changes ch where ch.appointment_id=aid and ch.status='Solicitado')
  then raise exception 'Cancelamento exige revisão do atendimento, sinal, cashback ou pedidos pendentes.' using errcode='22023';end if;
  p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=aid then j||jsonb_build_object('status','Cancelado') else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality items(j,ord)));
 end loop;
 for a in select value from jsonb_array_elements(plan->'add') loop
   aid:=a->>'id';
   if aid is null or aid=any(ids) or exists(select 1 from jsonb_array_elements(p->'appointments') j where j->>'id'=aid) or a->>'recurrenceId' is distinct from sid
   or a->>'client' is distinct from seq->>'client' or a->>'service' is distinct from seq->>'service' or a->>'status' is distinct from 'Confirmado'
   or not pintart_private.valid_date(a->>'date') or coalesce(a->>'time','')!~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or (a->>'date')::date+(a->>'time')::time<=atnow
   or (a->>'time')::time<start_t or (a->>'date')::date+(a->>'time')::time+(a->>'duration')::integer*interval '1 minute'>(a->>'date')::date+end_t
   then raise exception 'Novo atendimento inválido.' using errcode='22023';end if;
   ids:=array_append(ids,aid);p:=jsonb_set(p,'{appointments}',(p->'appointments')||jsonb_build_array(a));
 end loop;
 meta:=plan->'meta';
 if meta is not null and meta<>'null'::jsonb then
  if meta->>'id' is distinct from sid or meta->>'client' is distinct from seq->>'client' or meta->>'service' is distinct from seq->>'service' then raise exception 'Dados da sequência inválidos.' using errcode='22023';end if;
  p:=jsonb_set(p,'{recurrences}',(select jsonb_agg(case when j->>'id'=sid then meta else j end order by ord) from jsonb_array_elements(p->'recurrences') with ordinality items(j,ord)));
 end if;
 p:=jsonb_set(p,'{recurrencePlans}',coalesce((select jsonb_agg(j order by ord) from jsonb_array_elements(p->'recurrencePlans') with ordinality items(j,ord) where j->>'id'<>plan_id),'[]'::jsonb));
 update public.pintart_state set version=v+1,payload=p where id=1 and version=v;
 if not found then raise exception 'Painel desatualizado.' using errcode='40001';end if;
 return jsonb_build_object('version',v+1,'payload',p);
end $$;
revoke all on function pintart_private.recurring_approve(text,integer) from public,anon,authenticated;
grant execute on function pintart_private.recurring_approve(text,integer) to authenticated;
create function public.pintart_recurring_approve(plan_id text,expected_version integer) returns jsonb
language sql security invoker set search_path='' as $$select pintart_private.recurring_approve(plan_id,expected_version)$$;
revoke all on function public.pintart_recurring_approve(text,integer) from public,anon,authenticated;
grant execute on function public.pintart_recurring_approve(text,integer) to authenticated;
CREATE OR REPLACE FUNCTION pintart_private.write_relational_state()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 perform pintart_private.validate_phone_format(new.payload,prior);
 perform pintart_private.validate_recurring_metadata(new.payload,prior);
 perform pintart_private.validate_finance_transition(new.payload,prior);
 perform pintart_private.validate_fiscal(new.payload);
 perform pintart_private.validate_directory(new.payload,prior);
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
end $function$
;
CREATE OR REPLACE FUNCTION pintart_private.operational_backup()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare h pintart_private.state_head%rowtype; p jsonb; records jsonb; result jsonb;
begin
 if (select auth.uid()) is null or not (select pintart_private.is_admin())
    or (select auth.jwt()->>'aal') is distinct from 'aal2'
 then raise exception 'Backup exige acesso administrativo com segundo fator.' using errcode='42501';end if;
 select * into strict h from pintart_private.state_head where id=1;
 if not pintart_core.snapshot_integrity() or (select source_version from pintart_core.sync_cursor where id=1) is distinct from h.version
 then raise exception 'Inconsistência relacional. Backup não gerado.' using errcode='23514';end if;
 p:=pintart_core.reconstruct_state();
 -- Explicit allowlist: no Auth users, tokens, MFA factors, password hashes,
 -- administrative allowlist, internal archive or authentication settings.
 records:=jsonb_build_object(
  'audit',coalesce((select jsonb_agg(to_jsonb(t) order by t.version) from pintart_private.audit t),'[]'::jsonb),
  'automation_alerts',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.automation_alerts t),'[]'::jsonb),
  'cashback_requests',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.cashback_requests t),'[]'::jsonb),
  'customer_access',coalesce((select jsonb_agg(to_jsonb(t) order by t.client_id) from pintart_private.customer_access t),'[]'::jsonb),
  'customer_access_events',coalesce((select jsonb_agg(to_jsonb(t)||jsonb_build_object('id',t.id::text) order by t.id) from pintart_private.customer_access_events t),'[]'::jsonb),
  'financial_month_events',coalesce((select jsonb_agg(to_jsonb(t)||jsonb_build_object('id',t.id::text) order by t.id) from pintart_private.financial_month_events t),'[]'::jsonb),
  'portal_changes',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_changes t),'[]'::jsonb),
  'portal_requests',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_requests t),'[]'::jsonb),
  'portal_waitlist',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_waitlist t),'[]'::jsonb),
  'receipts',coalesce((select jsonb_agg(to_jsonb(t)||jsonb_build_object('receipt_no',t.receipt_no::text) order by t.receipt_no) from pintart_private.receipts t),'[]'::jsonb),
  'phone_identities',coalesce((select jsonb_agg(to_jsonb(t) order by t.client_id) from pintart_private.phone_identities t),'[]'::jsonb),
  'recurring_moves',coalesce((select jsonb_agg(to_jsonb(t) order by t.applied_version,t.id) from pintart_private.recurring_moves t),'[]'::jsonb)
 );
 result:=jsonb_build_object('source','cloud','scope','operational','schemaVersion',3,'version',h.version,
  'capturedAt',statement_timestamp(),'payload',p,'records',records,
  'counts',(select jsonb_object_agg(k,jsonb_array_length(v)) from jsonb_each(records) e(k,v)));
 -- Keep an explicit size ceiling well below client-side encrypted-file limit.
 if octet_length(result::text)>25000000 then
   raise exception 'Cópia operacional muito grande. Solicite exportação administrativa do banco.' using errcode='54000';end if;
 return result;
end $function$
;
