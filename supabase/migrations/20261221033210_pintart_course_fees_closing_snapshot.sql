CREATE OR REPLACE FUNCTION pintart_private.finance_snapshot(p jsonb, m date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 with l as (select x j,(x->>'amount')::numeric amt from jsonb_array_elements(p->'ledger') x where (x->>'date')::date>=m and (x->>'date')::date<(m+interval '1 month')::date),
 a as (select x j,(x->>'price')::numeric price,coalesce((x->>'cashbackDiscount')::numeric,0) discount,coalesce((x->>'cost')::numeric,0) cost from jsonb_array_elements(p->'appointments') x where x->>'status'='Concluído' and (x->>'completedAt')::date>=m and (x->>'completedAt')::date<(m+interval '1 month')::date)
 select jsonb_build_object(
 'received',coalesce(sum(amt) filter(where j->>'type'='Entrada' and j->>'status'='Pago'),0),
 'paid',coalesce(sum(amt) filter(where j->>'type'='Saída' and j->>'status'='Pago'),0),
 'receivable',coalesce(sum(amt) filter(where j->>'type'='Entrada' and j->>'status'<>'Pago'),0),
 'payable',coalesce(sum(amt) filter(where j->>'type'='Saída' and j->>'status'<>'Pago'),0),
 'fees',coalesce(sum(amt) filter(where (j->>'financeAdjustment'='fee' or j->>'courseEntryKind'='fee')),0),
 'refunds',coalesce(sum(amt) filter(where j->>'financeAdjustment'='refund'),0),
 'ledger_count',count(*),
 'completed',(select count(*) from a),
 'gross',(select coalesce(sum(price),0) from a),
 'discount',(select coalesce(sum(discount),0) from a),
 'materials',(select coalesce(sum(cost),0) from a))
 from l;
$function$
;

