-- Synthetic CTE fixture: does not access production rows or modify data.
do $fixture$ declare p jsonb:=$json${"clients":[{"id":"c1","name":"Cliente fictícia","cpf":"NOT_INCLUDED","notes":"NOT_INCLUDED"},{"id":"c2","name":"Outra pessoa"}],"services":[{"id":"s1","name":"Manutenção","notes":"NOT_INCLUDED"}],"appointments":[{"id":"a1","client":"c1","service":"s1","status":"Concluído","completedAt":"2001-01-04","date":"2001-01-04","time":"14:00","price":100,"cashbackDiscount":10,"paymentMethod":"Misto","notes":"NOT_INCLUDED"},{"id":"a2","client":"c2","service":"s1","status":"Confirmado","date":"2001-01-05","time":"14:00","price":100}],"ledger":[{"id":"adv","date":"2000-12-25","type":"Entrada","status":"Pago","amount":30,"method":"Pix","pixAdvanceFor":"a1","pixBankRef":"NOT_INCLUDED"},{"id":"pay","date":"2001-01-04","type":"Entrada","status":"Pago","amount":60,"method":"Misto","appointmentId":"a1","payments":[{"method":"Cartão","amount":30},{"method":"Dinheiro","amount":30}],"desc":"NOT_INCLUDED"},{"id":"refund","date":"2001-02-01","type":"Saída","status":"Pago","amount":5,"method":"Pix","relatedEntryId":"pay","financeAdjustment":"refund"},{"id":"fee","date":"2001-01-04","type":"Saída","status":"Pago","amount":2,"method":"Pix","relatedEntryId":"pay","financeAdjustment":"fee"},{"id":"other","date":"2001-01-05","type":"Entrada","status":"Pago","amount":15,"method":"Pix","appointmentId":"a2","desc":"NOT_INCLUDED"}]}$json$::jsonb; rows jsonb:=$json$[{"id":"pay","date":"2001-01-04","type":"Entrada","status":"Pago","amount":60,"method":"Misto","appointmentId":"a1","payments":[{"method":"Cartão","amount":30},{"method":"Dinheiro","amount":30}],"desc":"NOT_INCLUDED"},{"id":"fee","date":"2001-01-04","type":"Saída","status":"Pago","amount":2,"method":"Pix","relatedEntryId":"pay","financeAdjustment":"fee"},{"id":"other","date":"2001-01-05","type":"Entrada","status":"Pago","amount":15,"method":"Pix","appointmentId":"a2","desc":"NOT_INCLUDED"}]$json$::jsonb; reportdata jsonb; start_day date:='2001-01-01';end_day date:='2001-01-31';begin
   with completed as (
     select a from jsonb_array_elements(coalesce(p->'appointments','[]')) a
      where a->>'status'='Concluído' and (a->>'completedAt')::date between start_day and end_day
   ), entries as (select j from jsonb_array_elements(coalesce(p->'ledger','[]')) j)
   select jsonb_build_object(
     'ledger', coalesce((select jsonb_agg(jsonb_build_object('date',j->>'date','type',j->>'type','status',j->>'status','amount',j->'amount') order by j->>'date',j->>'id') from jsonb_array_elements(rows) j),'[]'),
     'appointments', coalesce((select jsonb_agg(jsonb_build_object(
        'id',a->>'id','date',a->>'date','time',a->>'time','completedAt',a->>'completedAt',
        'price',a->'price','cashbackDiscount',coalesce(a->'cashbackDiscount','0'),'paymentMethod',a->>'paymentMethod',
        'client_name',(select c->>'name' from jsonb_array_elements(coalesce(p->'clients','[]')) c where c->>'id'=a->>'client' limit 1),
        'service_name',(select s->>'name' from jsonb_array_elements(coalesce(p->'services','[]')) s where s->>'id'=a->>'service' limit 1),
        'payments',coalesce((select jsonb_agg(jsonb_build_object(
           'id',j->>'id','date',j->>'date','type',j->>'type','status',j->>'status','amount',j->'amount','method',j->>'method',
           'kind',case when j->>'pixAdvanceFor'=a->>'id' then 'advance' when j->>'type'='Saída' then 'refund' else 'payment' end,
           'payments',coalesce((select jsonb_agg(jsonb_build_object('method',k->>'method','amount',k->'amount')) from jsonb_array_elements(case when jsonb_typeof(j->'payments')='array' then j->'payments' else '[]'::jsonb end) k),'[]')
        ) order by j->>'date',j->>'id') from entries payment_entry where
          (j->>'type'='Entrada' and (j->>'appointmentId'=a->>'id' or j->>'pixAdvanceFor'=a->>'id'))
          or (j->>'type'='Saída' and exists(select 1 from entries orig
             where orig.j->>'type'='Entrada' and (orig.j->>'appointmentId'=a->>'id' or orig.j->>'pixAdvanceFor'=a->>'id')
               and (payment_entry.j->>'pixRefundFor'=orig.j->>'id' or (payment_entry.j->>'financeAdjustment'='refund' and payment_entry.j->>'relatedEntryId'=orig.j->>'id'))))), '[]')
      ) order by a->>'completedAt',a->>'time',a->>'id') from completed),'[]')
   ) into reportdata;

if jsonb_array_length(reportdata->'appointments')<>1 or reportdata#>>'{appointments,0,client_name}'<>'Cliente fictícia' or reportdata#>>'{appointments,0,service_name}'<>'Manutenção' or jsonb_array_length(reportdata#>'{appointments,0,payments}')<>3 or reportdata#>>'{appointments,0,payments,0,kind}'<>'advance' or reportdata#>>'{appointments,0,payments,1,payments,1,method}'<>'Dinheiro' or reportdata#>>'{appointments,0,payments,2,kind}'<>'refund' or reportdata::text like '%NOT_INCLUDED%' or reportdata::text like '%Outra pessoa%' then raise exception 'Projection fixture failed';end if;
end $fixture$; select 'synthetic_projection_pass' as result;
