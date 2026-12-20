-- Require a new identifier for adjustments; preserve the actor in audit exports.
create or replace function pintart_private.validate_finance_transition(p jsonb,prior jsonb) returns void
language plpgsql stable security invoker set search_path='' as $$
declare r jsonb; source_row jsonb; old_row jsonb; prior_ledger jsonb; next_ledger jsonb; today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 prior_ledger:=pintart_private.record_lookup(prior->'ledger','id');
 next_ledger:=pintart_private.record_lookup(p->'ledger','id');
 -- Do not allow any alteration (including removal or moving dates) to a
 -- ledger entry or a completed service affecting a closed month.
 if exists(
   with closed as (
    select month from (select distinct on(month) month,action from pintart_private.financial_month_events order by month,id desc) q where action='close'
   ), changes as (
    select old.j o,new.j n,'ledger' k
      from jsonb_array_elements(prior->'ledger') old(j) full join jsonb_array_elements(p->'ledger') new(j) on old.j->>'id'=new.j->>'id'
      where old.j is distinct from new.j
    union all
    select old.j,new.j,'appointment'
      from jsonb_array_elements(prior->'appointments') old(j) full join jsonb_array_elements(p->'appointments') new(j) on old.j->>'id'=new.j->>'id'
      where old.j is distinct from new.j and (old.j->>'status'='Concluído' or new.j->>'status'='Concluído')
   ), dates as (
    select case when k='ledger' then o->>'date' when o->>'status'='Concluído' then o->>'completedAt' end as d from changes
    union all select case when k='ledger' then n->>'date' when n->>'status'='Concluído' then n->>'completedAt' end from changes
   )
   select 1 from dates d join closed c on left(d.d,7)=to_char(c.month,'YYYY-MM')
 ) then raise exception 'Mês financeiro fechado. Reabra com justificativa antes de alterar lançamentos.' using errcode='23514';end if;

 for r in select value from jsonb_array_elements(p->'ledger') loop
  if r ? 'costCenter' and (jsonb_typeof(r->'costCenter') is distinct from 'string' or coalesce(r->>'costCenter','') not in ('Serviços','Materiais e estoque','Despesas fixas','Marketing','Taxas financeiras','Reembolsos','Tributos','Outros','Não classificado')) then
   raise exception 'Centro de custo inválido.' using errcode='23514';end if;
  if r ? 'receiptRef' and (jsonb_typeof(r->'receiptRef') is distinct from 'string' or length(r->>'receiptRef')>200) then
   raise exception 'Referência de comprovante inválida.' using errcode='23514';end if;
  if r ? 'financeAdjustment' or r ? 'relatedEntryId' then
   source_row:=next_ledger->(r->>'relatedEntryId');
   old_row:=prior_ledger->(r->>'id');
   if coalesce(r->>'financeAdjustment','') not in ('fee','refund') or jsonb_typeof(r->'relatedEntryId') is distinct from 'string'
     or source_row is null or source_row->>'type' is distinct from 'Entrada' or source_row->>'status' is distinct from 'Pago'
     or source_row ? 'pixAdvanceFor' or source_row ? 'financeAdjustment' or r->>'id'=r->>'relatedEntryId'
     or r->>'type' is distinct from 'Saída' or r->>'status' is distinct from 'Pago'
     or r ?| array['appointmentId','purchaseId','pixAdvanceFor','pixRefundFor']
     or (r->>'amount')::numeric<=0 or (r->>'amount')::numeric<>round((r->>'amount')::numeric,2)
     or (r->>'date')::date<(source_row->>'date')::date or (r->>'date')::date>today
     or length(trim(coalesce(r->>'desc',''))) not between 1 and 500
     or r->>'costCenter' is distinct from (case when r->>'financeAdjustment'='fee' then 'Taxas financeiras' else 'Reembolsos' end)
     or r->>'cat' is distinct from (case when r->>'financeAdjustment'='fee' then 'Taxa financeira' else 'Reembolso' end)
    then raise exception 'Taxa ou reembolso inválido; use recebimento pago existente e valor compatível.' using errcode='23514';end if;
   if old_row is not null and not (old_row ? 'financeAdjustment') then
    raise exception 'O ajuste deve ser um novo lançamento.' using errcode='23514';end if;
   if old_row is null and source_row is distinct from prior_ledger->(r->>'relatedEntryId') then
    raise exception 'Registre e sincronize o recebimento antes do ajuste.' using errcode='23514';end if;
  end if;
 end loop;
 -- Linked adjustments and their originating receipts are audit records: no
 -- alteration/deletion through subsequent state updates, including imports.
 if exists(select 1 from jsonb_array_elements(prior->'ledger') x
   where x ? 'financeAdjustment' and (x is distinct from next_ledger->(x->>'id')
     or prior_ledger->(x->>'relatedEntryId') is distinct from next_ledger->(x->>'relatedEntryId')))
 then raise exception 'Taxas, reembolsos e recebimentos vinculados são imutáveis.' using errcode='23514';end if;
 if exists(
  select 1 from jsonb_array_elements(p->'ledger') x where x ? 'financeAdjustment'
  group by x->>'relatedEntryId',x->>'financeAdjustment'
  having sum((x->>'amount')::numeric)>(next_ledger->(x->>'relatedEntryId')->>'amount')::numeric
 ) then raise exception 'Total de taxas ou reembolsos excede o recebimento original.' using errcode='23514';end if;
end $$;

create or replace function pintart_private.finance_events(m date) returns jsonb
language sql stable security invoker set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',id::text,'action',action,'at',recorded_at,'reason',reason,'version',state_version,'actor',actor::text,'snapshot',snapshot) order by id desc),'[]'::jsonb)
 from (select * from pintart_private.financial_month_events where month=m order by id desc limit 100) r;
$$;
