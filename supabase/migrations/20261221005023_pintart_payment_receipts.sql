-- Administrative payment receipts; independent of the fiscal invoice and ledger.
create table pintart_private.receipts (
 id uuid primary key,
 receipt_no bigint generated always as identity unique,
 client_id text not null,
 service_id text not null,
 appointment_id text,
 client_name text not null,
 service_name text not null,
 issuer_name text not null check(char_length(issuer_name) between 1 and 120),
 issuer_professional text not null check(char_length(issuer_professional)<=120),
 issuer_document text not null check(char_length(issuer_document)<=60),
 service_date date,
 payment_date date not null,
 amount numeric(12,2) not null check(amount>0 and amount<=1000000000),
 payment_method text not null check(payment_method in ('Pix','Cartão','Cartão de crédito','Cartão de débito','Dinheiro','Transferência','Misto','Outro')),
 note text not null check(char_length(note)<=600),
 issued_at timestamptz not null default now(),
 issued_by uuid not null,
 voided_at timestamptz,
 void_reason text,
 voided_by uuid,
 check((voided_at is null and void_reason is null and voided_by is null) or (voided_at is not null and void_reason is not null and voided_by is not null))
);
create unique index pintart_receipts_active_appointment on pintart_private.receipts(appointment_id) where appointment_id is not null and voided_at is null;
create index pintart_receipts_payment_date on pintart_private.receipts(payment_date,receipt_no desc);
alter table pintart_private.receipts enable row level security;
revoke all on pintart_private.receipts from public,anon,authenticated;
revoke all on sequence pintart_private.receipts_receipt_no_seq from public,anon,authenticated;

create function pintart_private.receipts(action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 actor uuid:=auth.uid(); r pintart_private.receipts%rowtype;
 c pintart_core.clients%rowtype; s pintart_core.services%rowtype;
 a pintart_core.appointments%rowtype; rid uuid; y integer; offst integer;
 pd date; sd date; amt numeric; d date:=(now() at time zone 'America/Sao_Paulo')::date;
 rows jsonb; n bigint; reason text; expected numeric;
 ap text; nm text; prof text; doc text; method text; nt text;
begin
 if actor is null or not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2'
 then raise exception 'Recibos exigem acesso administrativo com segundo fator.' using errcode='42501';end if;
 if jsonb_typeof(args) is distinct from 'object' then raise exception 'Dados inválidos.' using errcode='22023';end if;
 if action='list' then
  y:=(args->>'year')::integer;offst:=coalesce((args->>'offset')::integer,0);
  if y is null or y not between 1900 and 2199 or offst not between 0 and 1000000 then raise exception 'Período inválido.' using errcode='22023';end if;
  select count(*) into n from pintart_private.receipts where payment_date>=make_date(y,1,1) and payment_date<make_date(y+1,1,1);
  select coalesce(jsonb_agg(to_jsonb(t)||jsonb_build_object('receipt_no',t.receipt_no::text) order by t.receipt_no desc),'[]'::jsonb) into rows from
   (select * from pintart_private.receipts where payment_date>=make_date(y,1,1) and payment_date<make_date(y+1,1,1) order by receipt_no desc limit 100 offset offst) t;
  return jsonb_build_object('rows',rows,'total',n);
 end if;
 if action not in ('get','issue','void') then raise exception 'Ação inválida.' using errcode='22023';end if;
 rid:=(args->>'id')::uuid;
 if rid is null then raise exception 'Identificador obrigatório.' using errcode='22023';end if;
 if action='issue' then
  -- Serialize retries for the same request UUID; they cannot create multiple receipts.
  perform pg_advisory_xact_lock(hashtextextended(rid::text,97236));
 end if;
 select * into r from pintart_private.receipts where id=rid;
 if action='issue' and not found then
  if args->'confirmed' is distinct from 'true'::jsonb then raise exception 'Confirme o recebimento antes de emitir.' using errcode='22023';end if;
  select * into c from pintart_core.clients where id=args->>'client_id';
  if not found then raise exception 'Selecione uma cliente cadastrada.' using errcode='22023';end if;
  select * into s from pintart_core.services where id=args->>'service_id';
  if not found then raise exception 'Selecione um procedimento cadastrado.' using errcode='22023';end if;
  if coalesce(args->>'amount','') !~ '^[0-9]{1,10}([.][0-9]{1,2})?$' then raise exception 'Valor inválido.' using errcode='22023';end if;
  amt:=(args->>'amount')::numeric;
  pd:=(args->>'payment_date')::date;sd:=nullif(args->>'service_date','')::date;
  if amt<=0 or amt>1000000000 or pd is null or pd>d or pd<date '1900-01-01' or (sd is not null and (sd>d or sd<date '1900-01-01')) then raise exception 'Confira o valor e as datas informadas.' using errcode='22023';end if;
  nm:=trim(coalesce(args->>'issuer_name',''));prof:=trim(coalesce(args->>'issuer_professional',''));doc:=trim(coalesce(args->>'issuer_document',''));nt:=trim(coalesce(args->>'note',''));method:=args->>'payment_method';
  if char_length(nm) not between 1 and 120 or char_length(prof)>120 or char_length(doc)>60 or char_length(nt)>600 or method is null or method not in ('Pix','Cartão','Cartão de crédito','Cartão de débito','Dinheiro','Transferência','Misto','Outro') then raise exception 'Confira os dados do recibo.' using errcode='22023';end if;
  ap:=nullif(args->>'appointment_id','');
  if ap is not null then
   select * into a from pintart_core.appointments where id=ap;
   if not found or a.client_id<>c.id or a.service_id<>s.id or a.status<>'Concluído' then raise exception 'Atendimento incompatível ou não concluído.' using errcode='22023';end if;
   if sd is distinct from a.appointment_date then raise exception 'A data deve corresponder ao atendimento.' using errcode='22023';end if;
   if exists(select 1 from pintart_private.receipts where appointment_id=ap and voided_at is null) then raise exception 'Este atendimento já possui um recibo ativo.' using errcode='23505';end if;
  end if;
  -- Amount and receipt details are explicitly confirmed by the administrator;
  -- this operation never changes payments, appointments, cashback or ledger.
  begin
   insert into pintart_private.receipts(id,client_id,service_id,appointment_id,client_name,service_name,issuer_name,issuer_professional,issuer_document,service_date,payment_date,amount,payment_method,note,issued_by)
    values(rid,c.id,s.id,ap,c.name,s.name,nm,prof,doc,sd,pd,amt,method,nt,actor) returning * into r;
  exception when unique_violation then raise exception 'Este atendimento já possui um recibo ativo.' using errcode='23505';end;
 elsif r.id is null then raise exception 'Recibo não encontrado.' using errcode='22023';
 elsif action='void' then
  reason:=trim(coalesce(args->>'reason',''));
  if char_length(reason) not between 3 and 300 then raise exception 'Informe o motivo do cancelamento (3 a 300 caracteres).' using errcode='22023';end if;
  if r.voided_at is null then
   update pintart_private.receipts set voided_at=now(),void_reason=reason,voided_by=actor where id=rid and voided_at is null returning * into r;
   if not found then select * into r from pintart_private.receipts where id=rid;end if;
  end if;
 end if;
 select * into c from pintart_core.clients where id=r.client_id;
 return jsonb_build_object('receipt',to_jsonb(r)||jsonb_build_object('receipt_no',r.receipt_no::text),
  'contact',case when r.voided_at is null and c.id is not null then jsonb_build_object('email',c.email,'phone',c.phone,'consent',c.consent) else '{}'::jsonb end);
end $$;
revoke all on function pintart_private.receipts(text,jsonb) from public,anon,authenticated;
grant execute on function pintart_private.receipts(text,jsonb) to authenticated;
create function public.pintart_receipts(action text,args jsonb) returns jsonb
language sql security invoker set search_path='' as $$
 select pintart_private.receipts(action,args)
$$;
revoke all on function public.pintart_receipts(text,jsonb) from public,anon,authenticated;
grant execute on function public.pintart_receipts(text,jsonb) to authenticated;

-- Business backup, not an Auth credential dump or a replacement for pg_dump.
-- A STABLE function reads all collections from the same statement MVCC snapshot.
create or replace function pintart_private.operational_backup() returns jsonb
language plpgsql stable security definer set search_path='' as $$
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
  'receipts',coalesce((select jsonb_agg(to_jsonb(t)||jsonb_build_object('receipt_no',t.receipt_no::text) order by t.receipt_no) from pintart_private.receipts t),'[]'::jsonb)
 );
 result:=jsonb_build_object('source','cloud','scope','operational','schemaVersion',2,'version',h.version,
  'capturedAt',statement_timestamp(),'payload',p,'records',records,
  'counts',(select jsonb_object_agg(k,jsonb_array_length(v)) from jsonb_each(records) e(k,v)));
 -- Keep an explicit size ceiling well below client-side encrypted-file limit.
 if octet_length(result::text)>25000000 then
   raise exception 'Cópia operacional muito grande. Solicite exportação administrativa do banco.' using errcode='54000';end if;
 return result;
end $$;
