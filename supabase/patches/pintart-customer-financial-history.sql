begin;
-- Private invoker helper: no direct customer grant. The existing workspace
-- dispatcher resolves the customer from the verified phone-session token.
create or replace function pintart_private.customer_financial_history(cid text, page_offset integer default 0)
returns jsonb language sql stable set search_path to '' as $$
with snapshot as (
 select payload p from public.pintart_state where id=1
), all_appts as (
 select a from snapshot cross join lateral jsonb_array_elements(p->'appointments') a
), appts as (
 select a from all_appts where a->>'client'=cid
), all_ledger as (
 select l from snapshot cross join lateral jsonb_array_elements(p->'ledger') l
), owned as (
 select l, a.a appointment from all_ledger
 left join appts a on a.a->>'id'=coalesce(l->>'appointmentId',l->>'pixAdvanceFor')
 where l->>'type'='Entrada' and l->>'status' in ('Pago','Pendente')
 and not (l ?| array['courseSaleId','purchaseId','fixedExpenseId','financeAdjustment','relatedEntryId','pixRefundFor','installmentGroupId'])
 and (a.a is not null or (not(l ?| array['appointmentId','pixAdvanceFor']) and l->>'clientId'=cid))
 and (l->>'amount')::numeric>0
), rows as (
 select l->>'id' as key, l->>'date' as "day", (l->>'amount')::numeric amount,
 case when l->>'status'='Pago' then 'paid' else 'pending' end status,
 case when l?'pixAdvanceFor' then 'Sinal de atendimento'
      when l?'appointmentId' then 'Pagamento de atendimento'
      when l?'manualChargeId' then 'Recebimento parcial'
      when l->>'status'='Pendente' then 'Cobrança avulsa'
      else 'Recebimento avulso' end || case when appointment is not null then coalesce((select ' · '||(s->>'name') from snapshot cross join lateral jsonb_array_elements(p->'services') s where s->>'id'=appointment->>'service' limit 1),'') else '' end label,
 case when l->>'status'='Pago' and l->>'method' in ('Pix','Cartão','Dinheiro','Transferência','Misto','Cashback') then l->>'method' else null end method,
 case when l->>'status'='Pago' and l->>'cardKind' in ('Crédito','Débito') then l->>'cardKind' else null end card_kind,
 case when l->>'status'='Pago' and l->>'method'='Misto' then
  coalesce((select jsonb_agg(jsonb_build_object('method',x->>'method','amount',(x->>'amount')::numeric))
   from jsonb_array_elements(case when jsonb_typeof(l->'payments')='array' then l->'payments' else '[]'::jsonb end) x
   where x->>'method' in ('Pix','Cartão','Dinheiro','Transferência') and (x->>'amount')::numeric>0),'[]'::jsonb)
  else '[]'::jsonb end parts
 from owned
 union all
 select r.l->>'id',r.l->>'date',(r.l->>'amount')::numeric,'refund','Estorno de pagamento',
 case when r.l->>'method' in ('Pix','Cartão','Dinheiro','Transferência') then r.l->>'method' else null end,
 null,'[]'::jsonb
 from all_ledger r join owned o on o.l->>'id'=coalesce(r.l->>'pixRefundFor',r.l->>'relatedEntryId')
 where r.l->>'type'='Saída' and r.l->>'status'='Pago' and o.l->>'status'='Pago'
 and (r.l?'pixRefundFor' or r.l->>'financeAdjustment'='refund')
 and (r.l->>'amount')::numeric>0
), upcoming as (
 select a->>'id' as key,a->>'date' as "day",
 greatest(0,(a->>'price')::numeric-coalesce((a->>'cashbackDiscount')::numeric,0)
 -coalesce((select sum((o.l->>'amount')::numeric) from owned o
  where coalesce(o.l->>'appointmentId',o.l->>'pixAdvanceFor')=a->>'id'
  and not exists(select 1 from all_ledger f where f.l->>'pixRefundFor'=o.l->>'id' and f.l->>'status'='Pago')),0)) amount,
 'scheduled' status,
 coalesce((select s->>'name' from snapshot cross join lateral jsonb_array_elements(p->'services') s where s->>'id'=a->>'service' limit 1),'Atendimento agendado') label,
 null::text method,null::text card_kind,'[]'::jsonb parts
 from appts where a->>'status' in ('Confirmado','Pendente')
), history as (select * from rows where status in ('paid','refund')),
 pend as (select * from rows where status='pending' union all select * from upcoming where amount>0),
 summary as (
 select coalesce(sum(amount) filter(where status='paid'),0) paid,coalesce(sum(amount) filter(where status='refund'),0) refunded from history
), pending_total as (select coalesce(sum(amount),0) pending from pend),
 selected as (select * from history order by "day" desc,key desc offset greatest(0,least(coalesce(page_offset,0),100000)) limit 50)
select jsonb_build_object('paid',summary.paid,'refunded',summary.refunded,'pending',pending_total.pending,
 'history',coalesce((select jsonb_agg(to_jsonb(selected)-'key' order by "day" desc,key desc) from selected),'[]'::jsonb),
 'pending_rows',coalesce((select jsonb_agg(to_jsonb(pend)-'key' order by "day",key) from pend),'[]'::jsonb),
 'history_count',(select count(*) from history), 'manual_debt',balance.b->'manual_debt','credit',balance.b->'credit')
from summary cross join pending_total cross join lateral (select pintart_private.customer_balance_summary(cid) b) balance;
$$;
revoke all on function pintart_private.customer_financial_history(text,integer) from public,anon,authenticated;
-- Guarded patch of the already-authorized private dispatcher, preserving all existing operations.
do $patch$
declare v text; needle text:=' if action=''special_list'' and not admin then'; replacement text:=' if action=''financial_history'' and not admin then
  if args ? ''client_id'' or (args ? ''offset'' and coalesce(args->>''offset'','''') !~ ''^[0-9]{1,6}$'') then raise exception ''Consulta inválida.'' using errcode=''22023'';end if;
  return pintart_private.customer_financial_history(cid,coalesce((args->>''offset'')::integer,0));
 end if;
 if action=''special_list'' and not admin then';
begin
 v:=pg_get_functiondef('pintart_private.customer_workspace(text,text,jsonb)'::regprocedure);
 if position('action=''financial_history'' and not admin' in v)=0 then
  if position(needle in v)=0 then raise exception 'Workspace dispatcher changed; migration stopped';end if;
  execute replace(v,needle,replacement);
 end if;
end $patch$;
commit;
