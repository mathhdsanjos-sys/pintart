-- Stage 14: financial controls, protected period events and audited close/reopen.
create table pintart_private.financial_month_events(
 id bigint generated always as identity primary key,
 month date not null check(extract(day from month)=1),
 action text not null check(action in ('close','reopen')),
 actor uuid not null,
 recorded_at timestamptz not null default now(),
 reason text not null check(length(trim(reason)) between 1 and 500),
 state_version integer not null check(state_version>=0),
 snapshot jsonb,
 check((action='close' and snapshot is not null and jsonb_typeof(snapshot)='object') or (action='reopen' and snapshot is null))
);
alter table pintart_private.financial_month_events enable row level security;
revoke all on table pintart_private.financial_month_events from public,anon,authenticated;
revoke all on sequence pintart_private.financial_month_events_id_seq from public,anon,authenticated;
create index financial_month_events_month_idx on pintart_private.financial_month_events(month,id desc);

create function pintart_private.finance_events(m date) returns jsonb
language sql stable security invoker set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',id::text,'action',action,'at',recorded_at,'reason',reason,'version',state_version,'snapshot',snapshot) order by id desc),'[]'::jsonb)
 from (select * from pintart_private.financial_month_events where month=m order by id desc limit 100) r;
$$;
revoke all on function pintart_private.finance_events(date) from public,anon,authenticated;

create function pintart_private.finance_snapshot(p jsonb,m date) returns jsonb
language sql stable security invoker set search_path='' as $$
 with l as (select x j,(x->>'amount')::numeric amt from jsonb_array_elements(p->'ledger') x where (x->>'date')::date>=m and (x->>'date')::date<(m+interval '1 month')::date),
 a as (select x j,(x->>'price')::numeric price,coalesce((x->>'cashbackDiscount')::numeric,0) discount,coalesce((x->>'cost')::numeric,0) cost from jsonb_array_elements(p->'appointments') x where x->>'status'='Concluído' and (x->>'completedAt')::date>=m and (x->>'completedAt')::date<(m+interval '1 month')::date)
 select jsonb_build_object(
 'received',coalesce(sum(amt) filter(where j->>'type'='Entrada' and j->>'status'='Pago'),0),
 'paid',coalesce(sum(amt) filter(where j->>'type'='Saída' and j->>'status'='Pago'),0),
 'receivable',coalesce(sum(amt) filter(where j->>'type'='Entrada' and j->>'status'<>'Pago'),0),
 'payable',coalesce(sum(amt) filter(where j->>'type'='Saída' and j->>'status'<>'Pago'),0),
 'fees',coalesce(sum(amt) filter(where j->>'financeAdjustment'='fee'),0),
 'refunds',coalesce(sum(amt) filter(where j->>'financeAdjustment'='refund'),0),
 'ledger_count',count(*),
 'completed',(select count(*) from a),
 'gross',(select coalesce(sum(price),0) from a),
 'discount',(select coalesce(sum(discount),0) from a),
 'materials',(select coalesce(sum(cost),0) from a))
 from l;
$$;
revoke all on function pintart_private.finance_snapshot(jsonb,date) from public,anon,authenticated;

-- Reached by the existing administrator-only, serialized canonical state write.
-- No grants to portal users or direct client table writes.
create function pintart_private.validate_finance_transition(p jsonb,prior jsonb) returns void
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
revoke all on function pintart_private.validate_finance_transition(jsonb,jsonb) from public,anon,authenticated;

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
 perform pintart_private.validate_finance_transition(new.payload,prior);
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
end $function$;
CREATE OR REPLACE FUNCTION pintart_private.admin_state_dispatch(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v integer; prior jsonb; p jsonb; removed text[]; uid uuid:=(select auth.uid()); m date; ev pintart_private.financial_month_events%rowtype; reason_text text;
begin
 if uid is null or not (select pintart_private.is_admin())
  then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501'; end if;
 if action in ('finance_list','finance_report','finance_close','finance_reopen') then
   if (select auth.jwt()->>'aal') is distinct from 'aal2' then raise exception 'Segundo fator obrigatório.' using errcode='42501';end if;
   if coalesce(args->>'month','') !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' or left(args->>'month',4)='0000' then raise exception 'Mês inválido.' using errcode='22023';end if;
   m:=((args->>'month')||'-01')::date;
   if action in ('finance_list','finance_report') then
    perform 1 from pintart_private.state_head where id=1 for share;
    if action='finance_list' then return jsonb_build_object('events',pintart_private.finance_events(m));end if;
    select payload,version into strict p,v from public.pintart_state where id=1;
    if not pintart_core.snapshot_integrity() or (select source_version from pintart_core.sync_cursor where id=1) is distinct from v then raise exception 'Dados relacionais inconsistentes.' using errcode='23514';end if;
    return jsonb_build_object('events',pintart_private.finance_events(m),'version',v,'payload',p);
   end if;
   perform 1 from pintart_private.state_head where id=1 for update;
   select payload,version into strict p,v from public.pintart_state where id=1;
   if args->>'version' is null or (args->>'version')::integer<>v then raise exception 'Painel desatualizado. Recarregue antes de fechar.' using errcode='40001';end if;
   if m>=date_trunc('month',now() at time zone 'America/Sao_Paulo')::date then raise exception 'Somente meses encerrados no calendário podem ser fechados.' using errcode='22023';end if;
   if not pintart_core.snapshot_integrity() or (select source_version from pintart_core.sync_cursor where id=1) is distinct from v then raise exception 'Dados relacionais inconsistentes.' using errcode='23514';end if;
   select * into ev from pintart_private.financial_month_events where month=m order by id desc limit 1;
   if (args->>'expected_event_id') is distinct from ev.id::text then raise exception 'Fechamento alterado por outra sessão. Atualize o histórico.' using errcode='40001';end if;
   reason_text:=trim(coalesce(args->>'reason',''));
   if length(reason_text) not between 1 and 500 then raise exception 'Informe uma justificativa de até 500 caracteres.' using errcode='22023';end if;
   if action='finance_close' then
    if ev.action='close' then raise exception 'Mês já fechado.' using errcode='22023';end if;
    insert into pintart_private.financial_month_events(month,action,actor,reason,state_version,snapshot) values(m,'close',uid,reason_text,v,pintart_private.finance_snapshot(p,m));
   else
    if ev.action is distinct from 'close' then raise exception 'Mês já está aberto.' using errcode='22023';end if;
    insert into pintart_private.financial_month_events(month,action,actor,reason,state_version) values(m,'reopen',uid,reason_text,v);
   end if;
   return jsonb_build_object('events',pintart_private.finance_events(m));
 elsif action='load' then
   perform 1 from pintart_private.state_head where id=1 for share;
    select payload,version into strict prior,v from public.pintart_state where id=1;
 elsif action='save' then
   perform 1 from pintart_private.state_head where id=1 for update;
    select payload,version into strict prior,v from public.pintart_state where id=1;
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
end $function$;

