-- Append-only course payment adjustments. Corrections invalidate erroneous
-- entries; real reversals/refunds retain the original and record cash out.
create table pintart_private.academy_payment_adjustments (
 id uuid primary key,
 payment_id uuid not null references pintart_private.academy_payments(id) on delete restrict,
 kind text not null check(kind in ('refund','reverse','correction')),
 adjustment_date date not null,
 amount numeric(12,2) not null check(amount>0),
 method text not null check(method in ('Pix','Cartão','Dinheiro','Transferência','Misto')),
 payments jsonb not null default '[]',
 fee_recovered numeric(12,2) not null default 0 check(fee_recovered>=0),
 fee_method text not null check(fee_method in ('Pix','Cartão','Dinheiro','Transferência')),
 proof_ref text not null default '' check(length(proof_ref)<=200),
 reason text not null check(length(reason) between 3 and 300),
 replacement_payment_id uuid references pintart_private.academy_payments(id) on delete restrict deferrable initially deferred,
 created_at timestamptz not null default now(),
 created_by uuid not null,
 check(kind='correction' or replacement_payment_id is null),
 check(kind<>'correction' or fee_recovered=0)
);
alter table pintart_private.academy_payment_adjustments enable row level security;
revoke all on pintart_private.academy_payment_adjustments from public,anon,authenticated,service_role;
create index academy_adjustments_payment on pintart_private.academy_payment_adjustments(payment_id);
create unique index academy_adjustments_correction on pintart_private.academy_payment_adjustments(payment_id) where kind='correction';
create function pintart_private.course_payment_balances()
returns table(payment_id uuid,net numeric,fee_net numeric,corrected boolean,adjusted boolean,refunded numeric,recovered numeric)
language sql stable set search_path='' as $$
 select p.id,case when coalesce(a.corrected,false) then 0 else p.amount-coalesce(a.refunded,0) end,
 case when coalesce(a.corrected,false) then 0 else p.fee-coalesce(a.recovered,0) end,
 coalesce(a.corrected,false),coalesce(a.adjusted,false),coalesce(a.refunded,0),coalesce(a.recovered,0)
 from pintart_private.academy_payments p left join lateral (
 select bool_or(kind='correction') corrected,count(*)>0 adjusted,
 sum(amount) filter(where kind<>'correction') refunded,sum(fee_recovered) recovered
 from pintart_private.academy_payment_adjustments x where x.payment_id=p.id
 ) a on true
$$;
revoke all on function pintart_private.course_payment_balances() from public,anon,authenticated,service_role;


create or replace function pintart_private.course_ledger_rows() returns setof jsonb language sql stable set search_path='' as $$
 with installments as (
 select i.*,s.client_id,s.client_name,s.course_name,s.id as sid,s.canceled_at,
 i.amount-coalesce((select sum(b.net) from pintart_private.academy_payments p join pintart_private.course_payment_balances() b on b.payment_id=p.id where p.installment_id=i.id),0) as remaining
 from pintart_private.academy_installments i join pintart_private.academy_sales s on s.id=i.sale_id
 ), paid as (
 select p.*,i.client_id,i.client_name,i.course_name,i.sid,i.installment_no,i.id as iid
 from pintart_private.academy_payments p join installments i on i.id=p.installment_id join pintart_private.course_payment_balances() b on b.payment_id=p.id where not b.corrected
 )
 select jsonb_build_object('id','course-due-'||i.id,'date',i.due_date,'type','Entrada','desc',left('Curso: '||i.course_name||' · '||i.client_name||' · parcela '||i.installment_no,500),
 'cat','Cursos','costCenter','Cursos','amount',i.remaining,'status','Pendente','method',i.method,'clientId',i.client_id,'courseSaleId',i.sid,'courseInstallmentId',i.id,'courseEntryKind','due')
 from installments i where i.remaining>0 and i.canceled_at is null
 union all
 select jsonb_build_object('id','course-paid-'||p.id,'date',p.payment_date,'type','Entrada','desc',left('Curso: '||p.course_name||' · '||p.client_name||' · parcela '||p.installment_no,500),
 'cat','Cursos','costCenter','Cursos','amount',p.amount,'status','Pago','method',p.method,'clientId',p.client_id,'courseSaleId',p.sid,'courseInstallmentId',p.iid,'coursePaymentId',p.id,'courseEntryKind','paid','receiptRef',p.proof_ref,'cardKind',p.card_kind)
 ||case when p.method='Misto' then jsonb_build_object('payments',p.payments) else '{}'::jsonb end from paid p
 union all
 select jsonb_build_object('id','course-fee-'||p.id,'date',p.payment_date,'type','Saída','desc',left('Taxa de recebimento · Curso: '||p.course_name||' · parcela '||p.installment_no,500),
 'cat','Taxa financeira','costCenter','Taxas financeiras','amount',p.fee,'status','Pago','method',p.fee_method,'courseSaleId',p.sid,'courseInstallmentId',p.iid,'coursePaymentId',p.id,'courseEntryKind','fee')
 from paid p where p.fee>0
 union all
 select jsonb_build_object('id','course-'||a.kind||'-'||a.id,'date',a.adjustment_date,'type','Saída','desc',left((case a.kind when 'reverse' then 'Estorno' else 'Reembolso' end)||' · Curso: '||p.course_name||' · parcela '||p.installment_no,500),
 'cat','Reembolso','costCenter','Reembolsos','amount',a.amount,'status','Pago','method',a.method,'clientId',p.client_id,'courseSaleId',p.sid,'courseInstallmentId',p.iid,'coursePaymentId',p.id,'courseAdjustmentId',a.id,'courseEntryKind',a.kind,'receiptRef',a.proof_ref)
 ||case when a.method='Misto' then jsonb_build_object('payments',a.payments) else '{}'::jsonb end
 from paid p join pintart_private.academy_payment_adjustments a on a.payment_id=p.id where a.kind<>'correction'
 union all
 select jsonb_build_object('id','course-fee-return-'||a.id,'date',a.adjustment_date,'type','Entrada','desc',left('Recuperação de taxa · Curso: '||p.course_name,500),
 'cat','Recuperação de taxa','costCenter','Taxas financeiras','amount',a.fee_recovered,'status','Pago','method',a.fee_method,'courseSaleId',p.sid,'courseInstallmentId',p.iid,'coursePaymentId',p.id,'courseAdjustmentId',a.id,'courseEntryKind','fee_return')
 from paid p join pintart_private.academy_payment_adjustments a on a.payment_id=p.id where a.kind<>'correction' and a.fee_recovered>0
 $$;

create or replace function pintart_private.validate_course_ledger(p jsonb) returns void language plpgsql stable set search_path='' as $$
begin
 if exists(
 with expected as (select x as r from pintart_private.course_ledger_rows() x),
 actual as (select x as r from jsonb_array_elements(p->'ledger') x where x ?| array['courseSaleId','courseInstallmentId','coursePaymentId','courseEntryKind','courseAdjustmentId'] or x->>'id' ~ '^course-(due|paid|fee|refund|reverse)-')
 select 1 from expected e full join actual a on e.r->>'id'=a.r->>'id' where e.r is distinct from a.r
 ) then raise exception 'Lançamentos de cursos só podem ser alterados pela venda vinculada.' using errcode='23514';end if;
 if exists(select 1 from jsonb_array_elements(p->'ledger') x where x ? 'financeAdjustment' and x->>'relatedEntryId' ~ '^course-paid-') then raise exception 'Taxas e ajustes dos cursos devem ser tratados na venda vinculada.' using errcode='23514';end if;
end $$;

create or replace function pintart_private.course_sale_summary(sid uuid) returns jsonb language sql stable set search_path='' as $$
 select to_jsonb(s)||jsonb_build_object('paid',coalesce(q.paid,0),'remaining',case when s.canceled_at is null then s.total-coalesce(q.paid,0) else 0 end,'fees',coalesce(q.fees,0),'refunded',coalesce(q.refunded,0),
 'status',case when s.canceled_at is not null then 'Cancelada' when s.total=coalesce(q.paid,0) then 'Quitada' when q.paid>0 then 'Parcial' else 'Pendente' end,
 'access_active',coalesce((select e.active from pintart_private.academy_enrollments e where e.course_id=s.course_id and e.client_id=s.client_id),false))
 from pintart_private.academy_sales s
 left join lateral(select sum(b.net) paid,sum(b.fee_net) fees,sum(b.refunded) refunded from pintart_private.academy_payments p join pintart_private.course_payment_balances() b on b.payment_id=p.id join pintart_private.academy_installments i on i.id=p.installment_id where i.sale_id=s.id) q on true
 where s.id=sid
 $$;

create or replace function pintart_private.course_sale_detail(sid uuid) returns jsonb language sql stable set search_path='' as $$
 select pintart_private.course_sale_summary(sid)||jsonb_build_object('installments',coalesce((select jsonb_agg(to_jsonb(i)||jsonb_build_object('paid',coalesce(q.paid,0),'remaining',case when s.canceled_at is null then i.amount-coalesce(q.paid,0) else 0 end,'payments',q.payments) order by i.installment_no)
 from pintart_private.academy_installments i join pintart_private.academy_sales s on s.id=i.sale_id
 left join lateral(select sum(b.net) paid,coalesce(jsonb_agg(to_jsonb(p)||jsonb_build_object('net',b.net,'fee_net',b.fee_net,'corrected',b.corrected,'adjusted',b.adjusted,'refunded',b.refunded,'recovered',b.recovered,'adjustments',coalesce((select jsonb_agg(to_jsonb(a) order by a.created_at,a.id) from pintart_private.academy_payment_adjustments a where a.payment_id=p.id),'[]'::jsonb),'receipt_history_id',(select r.id from pintart_private.receipts r where r.academy_payment_id=p.id order by r.issued_at desc limit 1),'receipt_id',(select r.id from pintart_private.receipts r where r.academy_payment_id=p.id and r.voided_at is null)) order by p.payment_date,p.created_at),'[]'::jsonb) payments from pintart_private.academy_payments p join pintart_private.course_payment_balances() b on b.payment_id=p.id where p.installment_id=i.id) q on true
 where i.sale_id=sid),'[]'::jsonb))
 $$;

create or replace function pintart_private.course_sales(action text,args jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); d date:=(now() at time zone 'America/Sao_Paulo')::date;
 s pintart_private.academy_sales%rowtype; i pintart_private.academy_installments%rowtype; pm pintart_private.academy_payments%rowtype; cr pintart_private.academy_courses%rowtype; cl pintart_core.clients%rowtype; r pintart_private.receipts%rowtype;
 rid uuid; sid uuid; iid uuid; gross numeric; disc numeric; amt numeric; fee numeric; pd date; due date; sd date; num integer; j integer; cents bigint; method text; fee_method text; card text; parts jsonb; proof text; reason text; totalpaid numeric; remaining numeric;
 original pintart_private.academy_payments%rowtype; bal record; adj_id uuid; recovered numeric; replacement uuid;
 p jsonb; q jsonb; out_ledger jsonb; ver integer; nm text; prof text; doc text; nt text;
begin
 if actor is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Vendas de cursos exigem acesso administrativo com segundo fator.' using errcode='42501';end if;
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>24000 then raise exception 'Dados inválidos.' using errcode='22023';end if;
 if action='list' then
  return coalesce((select jsonb_agg(pintart_private.course_sale_summary(x.id) order by x.sale_date desc,x.created_at desc) from pintart_private.academy_sales x where nullif(args->>'course','') is null or x.course_id=(args->>'course')::uuid),'[]'::jsonb);
 elsif action='detail' then
  return pintart_private.course_sale_detail((args->>'sale')::uuid);
 end if;
 if action not in ('create','payment','cancel','receipt','refund','reverse','correct') then raise exception 'Ação inválida.' using errcode='22023';end if;
 -- Same canonical state lock as appointments, ledger and closing operations.
 perform 1 from pintart_private.state_head where id=1 for update;
 select version,payload into strict ver,p from public.pintart_state where id=1;
 if action<>'receipt' and (args->>'version')::integer is distinct from ver then raise exception 'Painel desatualizado. Recarregue os dados antes de confirmar.' using errcode='40001';end if;
 if action='create' then
  rid:=(args->>'id')::uuid;
  if rid is null then raise exception 'Identificador obrigatório.' using errcode='22023';end if;
  if exists(select 1 from pintart_private.academy_sales x where x.id=rid) then raise exception 'Venda já cadastrada. Atualize a lista.' using errcode='23505';end if;
  select * into cr from pintart_private.academy_courses x where x.id=(args->>'course')::uuid for share;
  if not found then raise exception 'Selecione um curso cadastrado.' using errcode='22023';end if;
  select * into cl from pintart_core.clients x where x.id=args->>'client';
  if not found then raise exception 'Selecione uma cliente cadastrada.' using errcode='22023';end if;
  gross:=pintart_private.course_amount(args->>'gross');disc:=pintart_private.course_amount(coalesce(args->>'discount','0'));
  sd:=(args->>'sale_date')::date;due:=(args->>'first_due')::date;num:=(args->>'installments')::integer;method:=args->>'method';
  if gross<=0 or disc>gross or sd is null or sd<date '1900-01-01' or sd>d or due is null or due<sd or due>d+interval '5 years' or num is null or num not between 1 and 12 or method is null or method not in ('Pix','Cartão','Dinheiro','Transferência') or (gross-disc>0 and (gross-disc)*100<num) then raise exception 'Confira valores, datas e parcelas.' using errcode='22023';end if;
  if exists(select 1 from pintart_private.academy_sales x where x.course_id=cr.id and x.client_id=cl.id and x.canceled_at is null) then raise exception 'Já existe venda ativa deste curso para esta cliente.' using errcode='23505';end if;
  insert into pintart_private.academy_sales(id,course_id,client_id,course_name,client_name,sale_date,gross,discount,release_on_paid,note,created_by)
   values(rid,cr.id,cl.id,cr.title,cl.name,sd,gross,disc,coalesce((args->>'release_on_paid')::boolean,false),trim(coalesce(args->>'note','')),actor) returning * into s;
  cents:=((gross-disc)*100)::bigint;
  if cents>0 then
   for j in 1..num loop
    insert into pintart_private.academy_installments(sale_id,installment_no,due_date,amount,method)
     values(s.id,j,(due+(j-1)*interval '1 month')::date,((cents/num)+case when j<=cents%num then 1 else 0 end)/100.0,method);
   end loop;
  end if;
 else
  sid:=(args->>'sale')::uuid;select * into s from pintart_private.academy_sales x where x.id=sid for update;
  if not found then raise exception 'Venda não localizada.' using errcode='22023';end if;
  if s.canceled_at is not null then raise exception 'Venda cancelada.' using errcode='22023';end if;
  if action in ('refund','reverse','correct') then
   select a.* into original from pintart_private.academy_payments a join pintart_private.academy_installments b on b.id=a.installment_id where a.id=(args->>'payment')::uuid and b.sale_id=s.id for update of a;
   if not found then raise exception 'Recebimento não localizado.' using errcode='22023';end if;
   select * into strict bal from pintart_private.course_payment_balances() b where b.payment_id=original.id;
   reason:=trim(coalesce(args->>'reason',''));adj_id:=(args->>'id')::uuid;
   if adj_id is null or length(reason) not between 3 and 300 or args->'confirmed' is distinct from 'true'::jsonb then raise exception 'Confirme o ajuste e informe a justificativa.' using errcode='22023';end if;
   if bal.corrected or bal.net<=0 then raise exception 'Recebimento sem saldo ajustável.' using errcode='22023';end if;
   if action='correct' then
    if bal.adjusted then raise exception 'Recebimento com devolução real não pode ser corrigido.' using errcode='22023';end if;
    replacement:=nullif(args->>'replacement_id','')::uuid;
    insert into pintart_private.academy_payment_adjustments(id,payment_id,kind,adjustment_date,amount,method,payments,fee_method,reason,replacement_payment_id,created_by)
    values(adj_id,original.id,'correction',d,original.amount,original.method,original.payments,original.fee_method,reason,replacement,actor);
   else
    amt:=pintart_private.course_amount(args->>'amount');recovered:=pintart_private.course_amount(coalesce(args->>'fee_recovered','0'));pd:=(args->>'adjustment_date')::date;
    method:=args->>'method';fee_method:=coalesce(nullif(args->>'fee_method',''),'Cartão');parts:=coalesce(args->'payments','[]'::jsonb);proof:=trim(coalesce(args->>'proof_ref',''));
    if amt<=0 or amt>bal.net or recovered>bal.fee_net or pd is null or pd<original.payment_date or pd>d or method is null or method not in ('Pix','Cartão','Dinheiro','Transferência','Misto') or fee_method not in ('Pix','Cartão','Dinheiro','Transferência') or length(proof)>200 then raise exception 'Confira o valor devolvido, taxa recuperada, forma e data.' using errcode='22023';end if;
    if jsonb_typeof(parts) is distinct from 'array' or jsonb_array_length(parts)>4 then raise exception 'Divisão de pagamentos inválida.' using errcode='22023';end if;
    if method='Misto' then perform pintart_private.validate_payment_breakdown(jsonb_build_object('method',method,'amount',amt,'payments',parts));
    elsif jsonb_array_length(parts)<>0 then raise exception 'Divisão só para pagamento misto.' using errcode='22023';end if;
    insert into pintart_private.academy_payment_adjustments(id,payment_id,kind,adjustment_date,amount,method,payments,fee_recovered,fee_method,proof_ref,reason,created_by)
    values(adj_id,original.id,action,pd,amt,method,parts,recovered,fee_method,proof,reason,actor);
   end if;
   update pintart_private.receipts x set voided_at=now(),void_reason=left('Ajuste de pagamento: '||reason,300),voided_by=actor where x.academy_payment_id=original.id and x.voided_at is null;
  end if;
  if action='payment' or (action='correct' and replacement is not null) then
   if args->'confirmed' is distinct from 'true'::jsonb then raise exception 'Confirme o recebimento real.' using errcode='22023';end if;
   rid:=case when action='correct' then replacement else (args->>'id')::uuid end;iid:=case when action='correct' then original.installment_id else (args->>'installment')::uuid end;
   if rid is null then raise exception 'Identificador obrigatório.' using errcode='22023';end if;
   select * into i from pintart_private.academy_installments x where x.id=iid and x.sale_id=s.id for update;
   if not found then raise exception 'Parcela indisponível.' using errcode='22023';end if;
   if exists(select 1 from pintart_private.academy_payments x where x.id=rid) then raise exception 'Recebimento já registrado. Consulte o histórico.' using errcode='23505';end if;
   remaining:=i.amount-coalesce((select sum(b.net) from pintart_private.academy_payments x join pintart_private.course_payment_balances() b on b.payment_id=x.id where x.installment_id=i.id),0);
   amt:=pintart_private.course_amount(args->>'amount');fee:=pintart_private.course_amount(coalesce(args->>'fee','0'));pd:=(args->>'payment_date')::date;
   method:=args->>'method';fee_method:=coalesce(nullif(args->>'fee_method',''),'Cartão');card:=coalesce(args->>'card_kind','');parts:=coalesce(args->'payments','[]'::jsonb);proof:=trim(coalesce(args->>'proof_ref',''));
   if amt<=0 or amt>remaining or fee>amt or pd is null or pd<s.sale_date or pd>d or method is null or method not in ('Pix','Cartão','Dinheiro','Transferência','Misto') or fee_method not in ('Pix','Cartão','Dinheiro','Transferência') or length(proof)>200 or card not in ('','Crédito','Débito') then raise exception 'Confira valor, taxa, formas e data do recebimento.' using errcode='22023';end if;
   if jsonb_typeof(parts) is distinct from 'array' or jsonb_array_length(parts)>4 then raise exception 'Divisão de pagamentos inválida.' using errcode='22023';end if;
   if method='Misto' then
    perform pintart_private.validate_payment_breakdown(jsonb_build_object('method',method,'amount',amt,'payments',parts));
   elsif jsonb_array_length(parts)<>0 then raise exception 'Divisão só para pagamento misto.' using errcode='22023';end if;
   if card<>'' and method<>'Cartão' and not exists(select 1 from jsonb_array_elements(parts) x where x->>'method'='Cartão') then raise exception 'Tipo de cartão incompatível.' using errcode='22023';end if;
   insert into pintart_private.academy_payments(id,installment_id,payment_date,amount,method,payments,card_kind,fee,fee_method,proof_ref,created_by)
    values(rid,i.id,pd,amt,method,parts,card,fee,fee_method,proof,actor);
  elsif action='cancel' then
   reason:=trim(coalesce(args->>'reason',''));
   if length(reason) not between 3 and 300 or exists(select 1 from pintart_private.academy_payments a join pintart_private.academy_installments b on b.id=a.installment_id join pintart_private.course_payment_balances() z on z.payment_id=a.id where b.sale_id=s.id and z.net>0) then raise exception 'Só é possível cancelar venda sem saldo recebido, com justificativa.' using errcode='22023';end if;
   update pintart_private.academy_sales x set canceled_at=now(),canceled_by=actor,cancel_reason=reason where x.id=s.id returning * into s;
  elsif action='receipt' then
   rid:=(args->>'payment')::uuid;
   select a.* into pm from pintart_private.academy_payments a join pintart_private.academy_installments b on b.id=a.installment_id where a.id=rid and b.sale_id=s.id;
   if not found then raise exception 'Recebimento não localizado.' using errcode='22023';end if;
   if exists(select 1 from pintart_private.academy_payment_adjustments a where a.payment_id=pm.id) then raise exception 'Recebimento ajustado: consulte o histórico de recibos.' using errcode='22023';end if;
   select * into r from pintart_private.receipts x where x.academy_payment_id=pm.id and x.voided_at is null;
   if not found then
    if args->'confirmed' is distinct from 'true'::jsonb then raise exception 'Confirme a emissão.' using errcode='22023';end if;
    nm:=trim(coalesce(args->>'issuer_name',''));prof:=trim(coalesce(args->>'issuer_professional',''));doc:=trim(coalesce(args->>'issuer_document',''));
    nt:=trim(coalesce(args->>'note',''));
    select * into i from pintart_private.academy_installments x where x.id=pm.installment_id;
    nt:='Curso · parcela '||i.installment_no||case when pm.method='Misto' then ' · '||(select string_agg(x->>'method'||' R$ '||to_char((x->>'amount')::numeric,'FM999999990D00'),'; ' order by x->>'method') from jsonb_array_elements(pm.payments) x) else '' end||case when pm.card_kind<>'' then ' · Cartão: '||pm.card_kind else '' end||case when nt<>'' then ' · '||nt else '' end;
    if length(nm) not between 1 and 120 or length(prof)>120 or length(doc)>60 or length(nt)>600 then raise exception 'Confira os dados do recibo.' using errcode='22023';end if;
    insert into pintart_private.receipts(id,client_id,service_id,academy_payment_id,client_name,service_name,issuer_name,issuer_professional,issuer_document,service_date,payment_date,amount,payment_method,note,issued_by)
    values(gen_random_uuid(),s.client_id,null,pm.id,s.client_name,'Curso: '||s.course_name,nm,prof,doc,null,pm.payment_date,pm.amount,case when pm.method='Cartão' and pm.card_kind<>'' then 'Cartão de '||lower(pm.card_kind) else pm.method end,nt,actor) returning * into r;
   end if;
   return pintart_private.receipts('get',jsonb_build_object('id',r.id));
  end if;
 end if;
 -- A paid-in-full sale or fully discounted courtesy can release access only if
 -- the administrator explicitly opted in. Never revoke an independent enrollment.
 if action in ('create','payment','correct') and s.canceled_at is null and s.release_on_paid then
  select coalesce(sum(z.net),0) into totalpaid from pintart_private.academy_payments a join pintart_private.academy_installments b on b.id=a.installment_id join pintart_private.course_payment_balances() z on z.payment_id=a.id where b.sale_id=s.id;
  if totalpaid=s.total then
   insert into pintart_private.academy_enrollments(course_id,client_id,active) values(s.course_id,s.client_id,true)
    on conflict on constraint academy_enrollments_course_id_client_id_key do update set active=true,updated_at=now();
  end if;
 end if;
 if action in ('refund','reverse','correct','cancel') and args->'revoke_access'='true'::jsonb then
  update pintart_private.academy_enrollments e set active=false,updated_at=now() where e.course_id=s.course_id and e.client_id=s.client_id;
 end if;
 select coalesce(jsonb_agg(x order by n),'[]'::jsonb) into out_ledger from jsonb_array_elements(p->'ledger') with ordinality q(x,n)
  where not (x ? 'courseSaleId' and x->>'courseSaleId'=s.id::text);
 out_ledger:=out_ledger||coalesce((select jsonb_agg(x order by x->>'id') from pintart_private.course_ledger_rows() x where x->>'courseSaleId'=s.id::text),'[]'::jsonb);
 q:=pintart_private.admin_state_dispatch('save',jsonb_build_object('version',ver,'patch',jsonb_build_object('ledger',out_ledger),'remove','[]'::jsonb));
 return q||jsonb_build_object('sale',pintart_private.course_sale_detail(s.id));
end $$;

CREATE OR REPLACE FUNCTION pintart_private.operational_backup()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare h pintart_private.state_head%rowtype; p jsonb; records jsonb; result jsonb; backup_version integer:=5;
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
  'recurring_moves',coalesce((select jsonb_agg(to_jsonb(t) order by t.applied_version,t.id) from pintart_private.recurring_moves t),'[]'::jsonb),
  'customer_details',coalesce((select jsonb_agg(to_jsonb(t) order by t.client_id) from pintart_private.customer_details t),'[]'::jsonb),
  'customer_balance_events',coalesce((select jsonb_agg(to_jsonb(t) order by t.created_at,t.id) from pintart_private.customer_balance_events t),'[]'::jsonb),
  'customer_inspiration_uploads',coalesce((select jsonb_agg((to_jsonb(t)-'photo')||jsonb_build_object('photo_base64',replace(encode(t.photo,'base64'),E'\n','')) order by t.id) from pintart_private.customer_inspiration_uploads t),'[]'::jsonb),
  'customer_inspiration_favorites',coalesce((select jsonb_agg(to_jsonb(t)||jsonb_build_object('id',jsonb_build_array(t.client_id,t.kind,t.source_id)::text) order by t.client_id,t.kind,t.source_id) from pintart_private.customer_inspiration_favorites t),'[]'::jsonb),
  'portal_acknowledgments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_acknowledgments t),'[]'::jsonb),
  'portal_product_events',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_product_events t),'[]'::jsonb),
  'academy_courses',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_courses t),'[]'::jsonb),
  'academy_modules',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_modules t),'[]'::jsonb),
  'academy_lessons',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_lessons t),'[]'::jsonb),
  'academy_enrollments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_enrollments t),'[]'::jsonb),
  'academy_progress',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_progress t),'[]'::jsonb),
  'academy_comments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_comments t),'[]'::jsonb),
  'academy_materials',coalesce((select jsonb_agg((to_jsonb(t)-'pdf')||jsonb_build_object('pdf_base64',replace(encode(t.pdf,'base64'),E'\n','')) order by t.id) from pintart_private.academy_materials t),'[]'::jsonb),
  'academy_certificates',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_certificates t),'[]'::jsonb),
  'academy_sales',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_sales t),'[]'::jsonb),
  'academy_installments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_installments t),'[]'::jsonb),
  'academy_payments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_payments t),'[]'::jsonb),
  'academy_payment_adjustments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_payment_adjustments t),'[]'::jsonb)
 );
 -- Preserve compatibility for the currently deployed v4 UI while no v5
 -- records exist. Once new records exist, never silently omit them.
 if jsonb_array_length(records->'academy_payment_adjustments')>0 then
 backup_version:=8;
 else
 records:=records-'academy_payment_adjustments';
 if jsonb_array_length(records->'academy_sales')>0 then
 backup_version:=7;
 else
 records:=records-'academy_sales'-'academy_installments'-'academy_payments';
 if jsonb_array_length(records->'academy_courses')>0 then
 backup_version:=6;
 else
 records:=records-'academy_courses'-'academy_modules'-'academy_lessons'-'academy_enrollments'-'academy_progress'-'academy_comments'-'academy_materials'-'academy_certificates';
 if jsonb_array_length(records->'portal_acknowledgments')=0 and jsonb_array_length(records->'portal_product_events')=0 then
   records:=records-'portal_acknowledgments'-'portal_product_events';
   backup_version:=4;
 end if;
 end if;
 end if;
 end if;
 result:=jsonb_build_object('source','cloud','scope','operational','schemaVersion',backup_version,'version',h.version,
  'capturedAt',statement_timestamp(),'payload',p,'records',records,
  'counts',(select jsonb_object_agg(k,jsonb_array_length(v)) from jsonb_each(records) e(k,v)));
 -- Keep an explicit size ceiling well below client-side encrypted-file limit.
 if octet_length(result::text)>60000000 then
   raise exception 'Cópia operacional muito grande. Solicite exportação administrativa do banco.' using errcode='54000';end if;
 return result;
end $function$
;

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
 'fees',coalesce(sum(amt) filter(where (j->>'financeAdjustment'='fee' or j->>'courseEntryKind'='fee')),0)-coalesce(sum(amt) filter(where j->>'courseEntryKind'='fee_return'),0),
 'refunds',coalesce(sum(amt) filter(where (j->>'financeAdjustment'='refund' or j->>'courseEntryKind' in ('refund','reverse'))),0),
 'ledger_count',count(*),
 'completed',(select count(*) from a),
 'gross',(select coalesce(sum(price),0) from a),
 'discount',(select coalesce(sum(discount),0) from a),
 'materials',(select coalesce(sum(cost),0) from a))
 from l;
$function$
;

