begin;
do $qa$
declare p jsonb; prior jsonb; bad jsonb; ver integer; d text:=(now() at time zone 'America/Sao_Paulo')::date::text;
begin
 if (select count(*) from pintart_core.clients)<>0 then raise exception 'QA database not empty';end if;
 select payload,version into p,ver from public.pintart_state where id=1;
 p:=p||jsonb_build_object('clients',jsonb_build_array(jsonb_build_object('id','qa_cash_c','name','QA Cliente','email','qa-client-cash@example.invalid','cashback',0,'noshow',0,'consent',false)),
 'services',jsonb_build_array(jsonb_build_object('id','qa_cash_s','name','QA Manutencao','cat','Alongamento','price',100,'duration',60,'maintenance',21,'max',21,'active',true)),
 'appointments',jsonb_build_array(jsonb_build_object('id','qa_cash_a','client','qa_cash_c','service','qa_cash_s','date',d,'time','10:00','duration',60,'price',100,'status','Confirmado','extras',0)),
 'ledger','[]'::jsonb);
 prior:=p;
 p:=jsonb_set(p,'{appointments,0}',p#>'{appointments,0}'||jsonb_build_object('status','Concluído','cost',0,'completedAt',d,'paymentMethod','Misto'));
 p:=jsonb_set(p,'{ledger}',jsonb_build_array(
 jsonb_build_object('id','qa_cash_l','date',d,'type','Entrada','desc','QA atendimento','cat','Serviços','status','Pago','method','Misto','amount',100,'appointmentId','qa_cash_a','payments','[{"method":"Pix","amount":40},{"method":"Cartão","amount":30},{"method":"Dinheiro","amount":30}]'::jsonb),
 jsonb_build_object('id','qa_cash_extra','date',d,'type','Entrada','desc','QA extra','cat','Serviços avulsos','costCenter','Serviços','status','Pago','method','Dinheiro','amount',10,'clientId','qa_cash_c'),
 jsonb_build_object('id','qa_cash_due','date',d,'type','Entrada','desc','QA cobrança','cat','Serviços avulsos','costCenter','Serviços','status','Pendente','method','Pix','amount',50,'clientId','qa_cash_c')));
 perform pintart_private.validate_payload(p,prior);
 perform pintart_core.sync_state(p,ver);
 if (select payment_method from pintart_core.appointments where id='qa_cash_a')<>'Misto' then raise exception 'mixed method missing';end if;
 if (select sum(amount) from pintart_core.ledger_entries where status='Pago')<>110 then raise exception 'cash total incorrect';end if;
 if (select sum(amount) from pintart_core.ledger_entries where status='Pendente')<>50 then raise exception 'receivable total incorrect';end if;
 bad:=jsonb_set(p,'{ledger,0,payments,0,amount}','39');
 begin perform pintart_private.validate_payload(bad,prior);raise exception 'wrong mix accepted';exception when check_violation then null;end;
 bad:=jsonb_set(p,'{ledger}',(p->'ledger')||jsonb_build_array((p#>'{ledger,0}')||'{"id":"qa_duplicate"}'));
 begin perform pintart_private.validate_payload(bad,prior);raise exception 'duplicate accepted';exception when check_violation then null;end;
 bad:=jsonb_set(p,'{ledger,0,amount}','99');
 begin perform pintart_private.validate_payload(bad,prior);raise exception 'wrong settlement accepted';exception when check_violation then null;end;
end $qa$;
select 'PASS: mixed completion, valid split, relational sync, paid and due totals, wrong sum and duplicate rejected' result;
rollback;
