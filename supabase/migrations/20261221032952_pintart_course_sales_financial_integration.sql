-- Course sales: one authoritative record, installments and confirmed receipts.
-- The canonical ledger is generated atomically from these private records.
create table pintart_private.academy_sales (
 id uuid primary key,
 course_id uuid not null references pintart_private.academy_courses(id) on delete restrict,
 client_id text not null references pintart_core.clients(id) on delete restrict,
 course_name text not null,
 client_name text not null,
 sale_date date not null,
 gross numeric(12,2) not null check(gross>0 and gross<=1000000),
 discount numeric(12,2) not null check(discount>=0 and discount<=gross),
 total numeric(12,2) generated always as (gross-discount) stored,
 release_on_paid boolean not null,
 note text not null default '' check(length(note)<=500),
 created_at timestamptz not null default now(),
 created_by uuid not null,
 canceled_at timestamptz,
 canceled_by uuid,
 cancel_reason text,
 check((canceled_at is null and canceled_by is null and cancel_reason is null) or (canceled_at is not null and canceled_by is not null and length(cancel_reason) between 3 and 300))
);
create unique index academy_sales_active_unique on pintart_private.academy_sales(course_id,client_id) where canceled_at is null;
create index academy_sales_client on pintart_private.academy_sales(client_id);
create table pintart_private.academy_installments (
 id uuid primary key default gen_random_uuid(),
 sale_id uuid not null references pintart_private.academy_sales(id) on delete restrict,
 installment_no integer not null check(installment_no between 1 and 12),
 due_date date not null,
 amount numeric(12,2) not null check(amount>0),
 method text not null check(method in ('Pix','Cartão','Dinheiro','Transferência')),
 unique(sale_id,installment_no)
);
create table pintart_private.academy_payments (
 id uuid primary key,
 installment_id uuid not null references pintart_private.academy_installments(id) on delete restrict,
 payment_date date not null,
 amount numeric(12,2) not null check(amount>0),
 method text not null check(method in ('Pix','Cartão','Dinheiro','Transferência','Misto')),
 payments jsonb not null default '[]',
 card_kind text not null default '' check(card_kind in ('','Crédito','Débito')),
 fee numeric(12,2) not null default 0 check(fee>=0 and fee<=amount),
 fee_method text not null check(fee_method in ('Pix','Cartão','Dinheiro','Transferência')),
 proof_ref text not null default '' check(length(proof_ref)<=200),
 created_at timestamptz not null default now(),
 created_by uuid not null
);
create index academy_payments_installment on pintart_private.academy_payments(installment_id,payment_date);
alter table pintart_private.academy_sales enable row level security;
alter table pintart_private.academy_installments enable row level security;
alter table pintart_private.academy_payments enable row level security;
revoke all on pintart_private.academy_sales,pintart_private.academy_installments,pintart_private.academy_payments from public,anon,authenticated,service_role;

-- Existing receipt rendering, sharing, history and revocation are reused.
alter table pintart_private.receipts alter column service_id drop not null;
alter table pintart_private.receipts add column academy_payment_id uuid references pintart_private.academy_payments(id) on delete restrict;
alter table pintart_private.receipts add constraint receipts_exactly_one_origin check((service_id is not null and academy_payment_id is null) or (service_id is null and academy_payment_id is not null and appointment_id is null));
create unique index academy_receipt_active_payment on pintart_private.receipts(academy_payment_id) where academy_payment_id is not null and voided_at is null;

create function pintart_private.course_amount(v text) returns numeric language plpgsql immutable set search_path='' as $$
begin
 if coalesce(v,'') !~ '^[0-9]{1,7}([.][0-9]{1,2})?$' or v::numeric>1000000 then raise exception 'Valor inválido (até R$ 1 milhão e dois decimais).' using errcode='22023';end if;
 return v::numeric;
end $$;

-- Pending balances and verified payments have distinct immutable origin IDs.
-- Changes to open installments replace only their pending projection; paid rows
-- can never be altered from the generic ledger.
create function pintart_private.course_ledger_rows() returns setof jsonb language sql stable set search_path='' as $$
 with installments as (
 select i.*,s.client_id,s.client_name,s.course_name,s.id as sid,s.canceled_at,
 i.amount-coalesce((select sum(p.amount) from pintart_private.academy_payments p where p.installment_id=i.id),0) as remaining
 from pintart_private.academy_installments i join pintart_private.academy_sales s on s.id=i.sale_id
 ), paid as (
 select p.*,i.client_id,i.client_name,i.course_name,i.sid,i.installment_no,i.id as iid
 from pintart_private.academy_payments p join installments i on i.id=p.installment_id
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
 $$;
create function pintart_private.validate_course_ledger(p jsonb) returns void language plpgsql stable set search_path='' as $$
begin
 if exists(
 with expected as (select x as r from pintart_private.course_ledger_rows() x),
 actual as (select x as r from jsonb_array_elements(p->'ledger') x where x ?| array['courseSaleId','courseInstallmentId','coursePaymentId','courseEntryKind'] or x->>'id' ~ '^course-(due|paid|fee)-')
 select 1 from expected e full join actual a on e.r->>'id'=a.r->>'id' where e.r is distinct from a.r
 ) then raise exception 'Lançamentos de cursos só podem ser alterados pela venda vinculada.' using errcode='23514';end if;
 if exists(select 1 from jsonb_array_elements(p->'ledger') x where x ? 'financeAdjustment' and x->>'relatedEntryId' ~ '^course-paid-') then raise exception 'Taxas e ajustes dos cursos devem ser tratados na venda vinculada.' using errcode='23514';end if;
end $$;

create function pintart_private.course_sale_summary(sid uuid) returns jsonb language sql stable set search_path='' as $$
 select to_jsonb(s)||jsonb_build_object('paid',coalesce(q.paid,0),'remaining',case when s.canceled_at is null then s.total-coalesce(q.paid,0) else 0 end,'fees',coalesce(q.fees,0),
 'status',case when s.canceled_at is not null then 'Cancelada' when s.total=coalesce(q.paid,0) then 'Quitada' when q.paid>0 then 'Parcial' else 'Pendente' end,
 'access_active',coalesce((select e.active from pintart_private.academy_enrollments e where e.course_id=s.course_id and e.client_id=s.client_id),false))
 from pintart_private.academy_sales s
 left join lateral(select sum(p.amount) paid,sum(p.fee) fees from pintart_private.academy_payments p join pintart_private.academy_installments i on i.id=p.installment_id where i.sale_id=s.id) q on true
 where s.id=sid
 $$;
create function pintart_private.course_sale_detail(sid uuid) returns jsonb language sql stable set search_path='' as $$
 select pintart_private.course_sale_summary(sid)||jsonb_build_object('installments',coalesce((select jsonb_agg(to_jsonb(i)||jsonb_build_object('paid',coalesce(q.paid,0),'remaining',case when s.canceled_at is null then i.amount-coalesce(q.paid,0) else 0 end,'payments',q.payments) order by i.installment_no)
 from pintart_private.academy_installments i join pintart_private.academy_sales s on s.id=i.sale_id
 left join lateral(select sum(p.amount) paid,coalesce(jsonb_agg(to_jsonb(p)||jsonb_build_object('receipt_id',(select r.id from pintart_private.receipts r where r.academy_payment_id=p.id and r.voided_at is null)) order by p.payment_date,p.created_at),'[]'::jsonb) payments from pintart_private.academy_payments p where p.installment_id=i.id) q on true
 where i.sale_id=sid),'[]'::jsonb))
 $$;

create function pintart_private.course_sales(action text,args jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); d date:=(now() at time zone 'America/Sao_Paulo')::date;
 s pintart_private.academy_sales%rowtype; i pintart_private.academy_installments%rowtype; pm pintart_private.academy_payments%rowtype; cr pintart_private.academy_courses%rowtype; cl pintart_core.clients%rowtype; r pintart_private.receipts%rowtype;
 rid uuid; sid uuid; iid uuid; gross numeric; disc numeric; amt numeric; fee numeric; pd date; due date; sd date; num integer; j integer; cents bigint; method text; fee_method text; card text; parts jsonb; proof text; reason text; totalpaid numeric; remaining numeric;
 p jsonb; q jsonb; out_ledger jsonb; ver integer; nm text; prof text; doc text; nt text;
begin
 if actor is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Vendas de cursos exigem acesso administrativo com segundo fator.' using errcode='42501';end if;
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>24000 then raise exception 'Dados inválidos.' using errcode='22023';end if;
 if action='list' then
  return coalesce((select jsonb_agg(pintart_private.course_sale_summary(x.id) order by x.sale_date desc,x.created_at desc) from pintart_private.academy_sales x where nullif(args->>'course','') is null or x.course_id=(args->>'course')::uuid),'[]'::jsonb);
 elsif action='detail' then
  return pintart_private.course_sale_detail((args->>'sale')::uuid);
 end if;
 if action not in ('create','payment','cancel','receipt') then raise exception 'Ação inválida.' using errcode='22023';end if;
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
  if action='payment' then
   if args->'confirmed' is distinct from 'true'::jsonb then raise exception 'Confirme o recebimento real.' using errcode='22023';end if;
   rid:=(args->>'id')::uuid;iid:=(args->>'installment')::uuid;
   if rid is null then raise exception 'Identificador obrigatório.' using errcode='22023';end if;
   select * into i from pintart_private.academy_installments x where x.id=iid and x.sale_id=s.id for update;
   if not found then raise exception 'Parcela indisponível.' using errcode='22023';end if;
   if exists(select 1 from pintart_private.academy_payments x where x.id=rid) then raise exception 'Recebimento já registrado. Consulte o histórico.' using errcode='23505';end if;
   remaining:=i.amount-coalesce((select sum(x.amount) from pintart_private.academy_payments x where x.installment_id=i.id),0);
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
   if length(reason) not between 3 and 300 or exists(select 1 from pintart_private.academy_payments a join pintart_private.academy_installments b on b.id=a.installment_id where b.sale_id=s.id) then raise exception 'Só é possível cancelar venda sem recebimentos, com justificativa.' using errcode='22023';end if;
   update pintart_private.academy_sales x set canceled_at=now(),canceled_by=actor,cancel_reason=reason where x.id=s.id returning * into s;
  elsif action='receipt' then
   rid:=(args->>'payment')::uuid;
   select a.* into pm from pintart_private.academy_payments a join pintart_private.academy_installments b on b.id=a.installment_id where a.id=rid and b.sale_id=s.id;
   if not found then raise exception 'Recebimento não localizado.' using errcode='22023';end if;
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
 if action in ('create','payment') and s.canceled_at is null and s.release_on_paid then
  select coalesce(sum(a.amount),0) into totalpaid from pintart_private.academy_payments a join pintart_private.academy_installments b on b.id=a.installment_id where b.sale_id=s.id;
  if totalpaid=s.total then
   insert into pintart_private.academy_enrollments(course_id,client_id,active) values(s.course_id,s.client_id,true)
    on conflict on constraint academy_enrollments_course_id_client_id_key do update set active=true,updated_at=now();
  end if;
 end if;
 select coalesce(jsonb_agg(x order by n),'[]'::jsonb) into out_ledger from jsonb_array_elements(p->'ledger') with ordinality q(x,n)
  where not (x ? 'courseSaleId' and x->>'courseSaleId'=s.id::text);
 out_ledger:=out_ledger||coalesce((select jsonb_agg(x order by x->>'id') from pintart_private.course_ledger_rows() x where x->>'courseSaleId'=s.id::text),'[]'::jsonb);
 q:=pintart_private.admin_state_dispatch('save',jsonb_build_object('version',ver,'patch',jsonb_build_object('ledger',out_ledger),'remove','[]'::jsonb));
 return q||jsonb_build_object('sale',pintart_private.course_sale_detail(s.id));
end $$;
revoke all on function pintart_private.course_amount(text),pintart_private.course_ledger_rows(),pintart_private.validate_course_ledger(jsonb),pintart_private.course_sale_summary(uuid),pintart_private.course_sale_detail(uuid),pintart_private.course_sales(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function pintart_private.course_sales(text,jsonb) to authenticated;
create function public.pintart_course_sales(action text,args jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' return pintart_private.course_sales(action,args);
revoke all on function public.pintart_course_sales(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.pintart_course_sales(text,jsonb) to authenticated;
CREATE OR REPLACE FUNCTION pintart_private.validate_finance_transition(p jsonb, prior jsonb)
 RETURNS void
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare r jsonb; source_row jsonb; old_row jsonb; prior_ledger jsonb; next_ledger jsonb; today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 perform pintart_private.validate_course_ledger(p);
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
  if r ? 'costCenter' and (jsonb_typeof(r->'costCenter') is distinct from 'string' or coalesce(r->>'costCenter','') not in ('Serviços','Cursos','Materiais e estoque','Despesas fixas','Relacionamento com clientes','Marketing','Taxas financeiras','Reembolsos','Tributos','Outros','Não classificado')) then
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
end $function$
;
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
  'academy_payments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_payments t),'[]'::jsonb)
 );
 -- Preserve compatibility for the currently deployed v4 UI while no v5
 -- records exist. Once new records exist, never silently omit them.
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
 result:=jsonb_build_object('source','cloud','scope','operational','schemaVersion',backup_version,'version',h.version,
  'capturedAt',statement_timestamp(),'payload',p,'records',records,
  'counts',(select jsonb_object_agg(k,jsonb_array_length(v)) from jsonb_each(records) e(k,v)));
 -- Keep an explicit size ceiling well below client-side encrypted-file limit.
 if octet_length(result::text)>60000000 then
   raise exception 'Cópia operacional muito grande. Solicite exportação administrativa do banco.' using errcode='54000';end if;
 return result;
end $function$
;
