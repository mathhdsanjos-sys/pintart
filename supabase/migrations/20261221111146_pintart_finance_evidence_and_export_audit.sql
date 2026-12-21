-- Financial evidence: private Storage objects reserved by an MFA administrator.
-- Store the original entry snapshot (including a stable ID), not a foreign key
-- to the regenerated projection. Corrections never remove historical evidence.
create table pintart_private.finance_evidence (
 id uuid primary key default gen_random_uuid(),
 ledger_id text not null check(length(ledger_id) between 1 and 200),
 ledger_date date not null,
 ledger_snapshot jsonb not null check(jsonb_typeof(ledger_snapshot)='object'),
 state_version integer not null,
 object_key text not null unique check(object_key ~ '^evidence/[a-f0-9-]{36}\.(pdf|jpg|png)$'),
 file_name text not null check(length(file_name) between 1 and 150),
 mime text not null check(mime in ('application/pdf','image/jpeg','image/png')),
 file_size integer not null check(file_size between 1 and 2097152),
 sha256 text not null check(sha256 ~ '^[a-f0-9]{64}$'),
 category text not null check(category in ('Comprovante','Nota fiscal','Outro')),
 note text not null default '' check(length(note)<=500),
 status text not null default 'pending' check(status in ('pending','ready','void','abandoned')),
 created_at timestamptz not null default now(),
 created_by uuid not null,
 completed_at timestamptz,
 completed_by uuid,
 closed_at timestamptz,
 closed_by uuid,
 close_reason text,
 check((status in ('ready','void'))=(completed_at is not null and completed_by is not null)),
 check((status in ('void','abandoned'))=(closed_at is not null and closed_by is not null and length(close_reason) between 3 and 300))
);
create index finance_evidence_ledger on pintart_private.finance_evidence(ledger_id,created_at);
create index finance_evidence_date on pintart_private.finance_evidence(ledger_date);
create unique index finance_evidence_live_hash on pintart_private.finance_evidence(ledger_id,sha256) where status in ('pending','ready');
alter table pintart_private.finance_evidence enable row level security;
revoke all on table pintart_private.finance_evidence from public,anon,authenticated,service_role;

create table pintart_private.finance_export_events(
 id uuid primary key default gen_random_uuid(),
 export_id uuid not null,
 action text not null check(action in ('prepared','generated','print_requested','failed')),
 actor uuid not null,
 actor_email text not null,
 occurred_at timestamptz not null default now(),
 format text not null check(format in ('xlsx','monthly_csv','ledger_csv','print','package')),
 period_from date not null,
 period_to date not null check(period_to>=period_from),
 state_version integer not null,
 snapshot_hash text not null check(snapshot_hash ~ '^[a-f0-9]{64}$'),
 metadata jsonb not null default '{}'::jsonb check(jsonb_typeof(metadata)='object')
);
create unique index finance_export_prepared_once on pintart_private.finance_export_events(export_id) where action='prepared';
create unique index finance_export_completed_once on pintart_private.finance_export_events(export_id) where action<>'prepared';
create index finance_export_period on pintart_private.finance_export_events(period_from,period_to,occurred_at desc);
alter table pintart_private.finance_export_events enable row level security;
revoke all on table pintart_private.finance_export_events from public,anon,authenticated,service_role;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('pintart-finance-evidence','pintart-finance-evidence',false,2097152,array['application/pdf','image/jpeg','image/png']);
-- No update/delete or public object policy: even the administrator cannot
-- overwrite or erase finalized Storage evidence through the browser.
create function pintart_private.finance_evidence_access(key text,writing boolean)
returns boolean language sql stable security definer set search_path='' as $$
 select (select auth.uid()) is not null and (select auth.jwt()->>'aal')='aal2' and (select pintart_private.is_admin())
 and exists(select 1 from pintart_private.finance_evidence f where f.object_key=key
 and (case when writing then f.status='pending' and f.created_by=(select auth.uid()) else f.status in ('pending','ready','void') end))
$$;
revoke all on function pintart_private.finance_evidence_access(text,boolean) from public,anon,authenticated,service_role;
grant execute on function pintart_private.finance_evidence_access(text,boolean) to authenticated;
create policy pintart_finance_evidence_insert on storage.objects for insert to authenticated
with check(bucket_id='pintart-finance-evidence' and pintart_private.finance_evidence_access(name,true));
create policy pintart_finance_evidence_select on storage.objects for select to authenticated
using(bucket_id='pintart-finance-evidence' and pintart_private.finance_evidence_access(name,false));

create function pintart_private.finance_evidence_record(f pintart_private.finance_evidence,p jsonb)
returns jsonb language sql stable set search_path='' as $$
 select to_jsonb(f)||jsonb_build_object(
 'object_present',exists(select 1 from storage.objects o where o.bucket_id='pintart-finance-evidence' and o.name=f.object_key and o.archived_at is null and not coalesce(o.is_delete_marker,false)),
 'current_status',case when q.r is null then 'ausente' when q.r is not distinct from f.ledger_snapshot then 'original' else 'alterado' end,
 'current_date',q.r->>'date')
 from (select (select x from jsonb_array_elements(p->'ledger') x where x->>'id'=f.ledger_id limit 1) r) q
$$;
revoke all on function pintart_private.finance_evidence_record(pintart_private.finance_evidence,jsonb) from public,anon,authenticated,service_role;

create function pintart_private.finance_accounting(action text,args jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 uid uuid:=(select auth.uid()); aemail text; p jsonb; v integer;
 f pintart_private.finance_evidence%rowtype; ex pintart_private.finance_export_events%rowtype;
 l jsonb; entryid text; fileid uuid; observed jsonb; rec jsonb; rows jsonb; events jsonb; reportdata jsonb;
 ext text; mime text; fname text; reason text; category text; memo text; hash text; sz integer;
 start_day date; end_day date; m date; format text; origin text; typ text; method text; filters jsonb;
 eid uuid; snapshot_hash text; status_text text; outcome text; artifact_hash text; artifact_bytes bigint;
 total_files bigint; total_bytes bigint; month_state text; available jsonb;
begin
 if uid is null or not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2' then
  raise exception 'Acesso financeiro exige administração com segundo fator.' using errcode='42501';
 end if;
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>12000 then raise exception 'Dados inválidos.' using errcode='22023';end if;
 select u.email into strict aemail from auth.users u where u.id=uid;
 -- State writes use this same lock. Serialize new reservations and exports;
 -- no ledger state or close status can change while preparing the snapshot.
 perform 1 from pintart_private.state_head where id=1 for update;
 select payload,version into strict p,v from public.pintart_state where id=1;
 if action in ('reserve','prepare') then
  if args->>'version' is null or (args->>'version')::integer<>v then raise exception 'Painel desatualizado. Recarregue antes de continuar.' using errcode='40001';end if;
  if not pintart_core.snapshot_integrity() or (select source_version from pintart_core.sync_cursor where id=1) is distinct from v then raise exception 'Dados relacionais inconsistentes.' using errcode='23514';end if;
 end if;
 if action in ('list','audit','prepare') and (action<>'list' or coalesce(args->>'ledger_id','')='') then
   if action='prepare' and args->>'format'='ledger_csv' then
    if coalesce(args->>'from','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or coalesce(args->>'to','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Intervalo inválido.' using errcode='22023';end if;
    start_day:=(args->>'from')::date;end_day:=(args->>'to')::date;
    if end_day<start_day then raise exception 'Intervalo inválido.' using errcode='22023';end if;
   else
    if coalesce(args->>'month','') !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' or left(args->>'month',4)='0000' then raise exception 'Mês inválido.' using errcode='22023';end if;
    m:=((args->>'month')||'-01')::date;start_day:=m;end_day:=(m+interval '1 month - 1 day')::date;
   end if;
 end if;
 if action='list' then
  entryid:=nullif(args->>'ledger_id','');
  select coalesce(jsonb_agg(pintart_private.finance_evidence_record(x,p) order by x.created_at desc,x.id),'[]') into rows
   from pintart_private.finance_evidence x where (entryid is not null and x.ledger_id=entryid)
   or (entryid is null and (x.ledger_date between start_day and end_day or exists(select 1 from jsonb_array_elements(p->'ledger') j where j->>'id'=x.ledger_id and (j->>'date')::date between start_day and end_day)));
  select count(*),coalesce(sum(file_size),0) into total_files,total_bytes from pintart_private.finance_evidence x
    where x.status<>'abandoned' or exists(select 1 from storage.objects o where o.bucket_id='pintart-finance-evidence' and o.name=x.object_key and o.archived_at is null and not coalesce(o.is_delete_marker,false));
  return jsonb_build_object('rows',rows,'used_bytes',total_bytes,'max_bytes',20971520,'used_files',total_files,'max_files',80);
 elsif action='reserve' then
  entryid:=args->>'ledger_id';select x into l from jsonb_array_elements(p->'ledger') x where x->>'id'=entryid limit 1;
  if l is null then raise exception 'Lançamento não localizado. Recarregue o financeiro.' using errcode='22023';end if;
  mime:=args->>'mime';fname:=trim(coalesce(args->>'file_name',''));hash:=args->>'sha256';category:=args->>'category';memo:=trim(coalesce(args->>'note',''));
  if coalesce(args->>'file_size','') !~ '^[0-9]{1,7}$' then raise exception 'Arquivo inválido.' using errcode='22023';end if;
  sz:=(args->>'file_size')::integer;
  if mime is null or mime not in ('application/pdf','image/jpeg','image/png') or sz not between 1 and 2097152 or length(fname) not between 1 and 150 or fname ~ '[[:cntrl:]/\\]' or hash is null or hash !~ '^[a-f0-9]{64}$' or category is null or category not in ('Comprovante','Nota fiscal','Outro') or length(memo)>500 then raise exception 'Selecione PDF, JPG ou PNG de até 2 MB e confira o nome.' using errcode='22023';end if;
  select * into f from pintart_private.finance_evidence x where x.ledger_id=entryid and x.sha256=hash and x.status in ('pending','ready');
  if found then
   if f.status='pending' and f.created_by<>uid then raise exception 'Envio pendente de outro administrador. Revise o histórico.' using errcode='22023';end if;
   if f.mime<>mime or f.file_size<>sz then raise exception 'Arquivo não corresponde à reserva.' using errcode='22023';end if;
   return pintart_private.finance_evidence_record(f,p);
  end if;
  select count(*),coalesce(sum(file_size),0) into total_files,total_bytes from pintart_private.finance_evidence x where x.status<>'abandoned' or exists(select 1 from storage.objects o where o.bucket_id='pintart-finance-evidence' and o.name=x.object_key and o.archived_at is null and not coalesce(o.is_delete_marker,false));
  if total_files>=80 or total_bytes+sz>20971520 then raise exception 'Limite de comprovantes atingido. Exporte a documentação e revise a capacidade com a administração.' using errcode='54000';end if;
  fileid:=gen_random_uuid();ext:=case mime when 'application/pdf' then '.pdf' when 'image/jpeg' then '.jpg' else '.png' end;
  insert into pintart_private.finance_evidence(id,ledger_id,ledger_date,ledger_snapshot,state_version,object_key,file_name,mime,file_size,sha256,category,note,created_by)
  values(fileid,entryid,(l->>'date')::date,l,v,'evidence/'||fileid::text||ext,fname,mime,sz,hash,category,memo,uid) returning * into f;
  return pintart_private.finance_evidence_record(f,p);
 elsif action in ('complete','void','abandon','get') then
  if coalesce(args->>'id','') !~ '^[a-f0-9-]{36}$' then raise exception 'Identificador inválido.' using errcode='22023';end if;
  select * into f from pintart_private.finance_evidence x where x.id=(args->>'id')::uuid for update;
  if not found then raise exception 'Comprovante não encontrado.' using errcode='22023';end if;
  if action='complete' then
   if f.status='ready' then return pintart_private.finance_evidence_record(f,p);end if;
   if f.status<>'pending' or f.created_by<>uid or args->>'sha256' is distinct from f.sha256 then raise exception 'Reserva indisponível ou arquivo divergente.' using errcode='22023';end if;
   select o.metadata into observed from storage.objects o where o.bucket_id='pintart-finance-evidence' and o.name=f.object_key and o.archived_at is null and not coalesce(o.is_delete_marker,false);
   if not found or coalesce(observed->>'size','') !~ '^[0-9]+$' or (observed->>'size')::bigint<>f.file_size or (observed->>'mimetype') is distinct from f.mime then raise exception 'Arquivo ausente ou tamanho/formato divergente no Storage.' using errcode='22023';end if;
   update pintart_private.finance_evidence set status='ready',completed_at=now(),completed_by=uid where id=f.id returning * into f;
  elsif action in ('void','abandon') then
   reason:=trim(coalesce(args->>'reason',''));
   if length(reason) not between 3 and 300 or (action='void' and f.status<>'ready') or (action='abandon' and f.status<>'pending') then raise exception 'Comprovante indisponível ou justificativa inválida.' using errcode='22023';end if;
   update pintart_private.finance_evidence set status=case when action='void' then 'void' else 'abandoned' end,closed_at=now(),closed_by=uid,close_reason=reason where id=f.id returning * into f;
  end if;
  return pintart_private.finance_evidence_record(f,p);
 elsif action='audit' then
  select coalesce(jsonb_agg(to_jsonb(x) order by occurred_at desc,id),'[]') into rows from
   (select * from pintart_private.finance_export_events where period_from<=end_day and period_to>=start_day order by occurred_at desc,id limit 300) x;
  return jsonb_build_object('rows',rows,'limit',300);
 elsif action='prepare' then
  format:=args->>'format';
  if format is null or format not in ('xlsx','monthly_csv','ledger_csv','print','package') then raise exception 'Formato inválido.' using errcode='22023';end if;
  origin:=coalesce(args->>'origin','');typ:=coalesce(args->>'type','');method:=coalesce(args->>'method','');
  if format<>'ledger_csv' then origin:='';typ:='';method:='';end if;
  if origin not in ('','courses','services','fixed','purchases','other') or typ not in ('','Entrada','Saída') or method not in ('','Pix','Cartão','Dinheiro','Transferência','Misto','Cashback') then raise exception 'Filtro inválido.' using errcode='22023';end if;
  filters:=jsonb_build_object('origin',origin,'type',typ,'method',method);
  select coalesce(jsonb_agg(x order by x->>'date',x->>'id'),'[]') into rows from jsonb_array_elements(p->'ledger') x
    where (x->>'date')::date between start_day and end_day and (typ='' or x->>'type'=typ)
      and (origin='' or origin=(case when nullif(x->>'courseSaleId','') is not null then 'courses' when coalesce(nullif(x->>'appointmentId',''),nullif(x->>'pixAdvanceFor',''),nullif(x->>'pixRefundFor','')) is not null then 'services' when nullif(x->>'fixedExpenseId','') is not null then 'fixed' when nullif(x->>'purchaseId','') is not null then 'purchases' else 'other' end))
      and (method='' or x->>'method'=method or (x->>'method'='Misto' and exists(select 1 from jsonb_array_elements(coalesce(x->'payments','[]')) part where part->>'method'=method)));
  -- Export only financial data necessary to reproduce reports, never the full
  -- administrative payload (private observations, birthdays, media, etc.).
  if format='ledger_csv' then
   reportdata:=jsonb_build_object('ledger',rows);events:='[]';available:='[]';month_state:='intervalo';
  else
   reportdata:=jsonb_build_object('ledger',rows,
       'appointments',coalesce((select jsonb_agg(jsonb_build_object('id',x->>'id','status',x->>'status','completedAt',x->>'completedAt','price',x->'price','cashbackDiscount',coalesce(x->'cashbackDiscount','0'),'cost',coalesce(x->'cost','0'),'service',x->>'service','client',x->>'client')) from jsonb_array_elements(p->'appointments') x where x->>'status'='Concluído' and (x->>'completedAt')::date between start_day and end_day),'[]'),
       'services',coalesce((select jsonb_agg(jsonb_build_object('id',x->>'id','name',x->>'name')) from jsonb_array_elements(p->'services') x),'[]'),
       'settings',jsonb_build_object('studio',p#>>'{settings,studio}'),
       'fiscalTasks',coalesce((select jsonb_agg(x) from jsonb_array_elements(coalesce(p->'fiscalTasks','[]')) x where x->>'competence'=args->>'month'),'[]'),
       'fiscalMonths',coalesce((select jsonb_agg(x) from jsonb_array_elements(coalesce(p->'fiscalMonths','[]')) x where x->>'id'=args->>'month'),'[]'),
       'fiscalInvoices',coalesce((select jsonb_agg(x) from jsonb_array_elements(coalesce(p->'fiscalInvoices','[]')) x where exists(select 1 from jsonb_array_elements(p->'appointments') a where a->>'id'=x->>'id' and a->>'status'='Concluído' and (a->>'completedAt')::date between start_day and end_day)),'[]'));
   events:=pintart_private.finance_events(m);
   month_state:=case when events->0->>'action'='close' then 'fechado' else 'aberto' end;
   if format='package' then
    select coalesce(jsonb_agg(pintart_private.finance_evidence_record(x,p) order by x.created_at,x.id),'[]') into available
    from pintart_private.finance_evidence x where x.ledger_date between start_day and end_day or exists(select 1 from jsonb_array_elements(rows) j where j->>'id'=x.ledger_id);
   else available:='[]';end if;
  end if;
  rec:=jsonb_build_object('format',format,'from',start_day,'to',end_day,'version',v,'filters',filters,'month_state',month_state,'payload',reportdata,'events',events,'attachments',available);
  snapshot_hash:=encode(extensions.digest(convert_to(rec::text,'UTF8'),'sha256'),'hex');eid:=gen_random_uuid();
  insert into pintart_private.finance_export_events(export_id,action,actor,actor_email,format,period_from,period_to,state_version,snapshot_hash,metadata)
   values(eid,'prepared',uid,aemail,format,start_day,end_day,v,snapshot_hash,jsonb_build_object('filters',filters,'month_state',month_state,'ledger_count',jsonb_array_length(rows),'attachments_count',jsonb_array_length(available)));
  return rec||jsonb_build_object('export_id',eid,'snapshot_hash',snapshot_hash,'prepared_at',now());
 elsif action='finish' then
  if coalesce(args->>'export_id','') !~ '^[a-f0-9-]{36}$' then raise exception 'Exportação inválida.' using errcode='22023';end if;
  select * into ex from pintart_private.finance_export_events x where x.export_id=(args->>'export_id')::uuid and x.action='prepared' and x.actor=uid;
  if not found then raise exception 'Exportação não localizada.' using errcode='22023';end if;
  outcome:=args->>'outcome';artifact_hash:=args->>'sha256';
  if outcome='generated' and ex.format<>'print' then
    if artifact_hash is null or artifact_hash !~ '^[a-f0-9]{64}$' or coalesce(args->>'size','') !~ '^[0-9]{1,9}$' then raise exception 'Integridade do arquivo inválida.' using errcode='22023';end if;
    artifact_bytes:=(args->>'size')::bigint;
    if artifact_bytes not between 1 and 100000000 then raise exception 'Tamanho de arquivo inválido.' using errcode='22023';end if;
    rec:=jsonb_build_object('artifact_sha256',artifact_hash,'artifact_bytes',artifact_bytes);
  elsif outcome='print_requested' and ex.format='print' then rec:='{}';
  elsif outcome='failed' then rec:='{}';
  else raise exception 'Resultado inválido.' using errcode='22023';end if;
  insert into pintart_private.finance_export_events(export_id,action,actor,actor_email,format,period_from,period_to,state_version,snapshot_hash,metadata)
   values(ex.export_id,outcome,uid,aemail,ex.format,ex.period_from,ex.period_to,ex.state_version,ex.snapshot_hash,rec)
   on conflict (export_id) where action<>'prepared' do nothing;
  select to_jsonb(x) into rec from pintart_private.finance_export_events x where x.export_id=ex.export_id and x.action<>'prepared';
  return rec;
 end if;
 raise exception 'Ação inválida.' using errcode='22023';
end $$;
revoke all on function pintart_private.finance_accounting(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function pintart_private.finance_accounting(text,jsonb) to authenticated;
create function public.pintart_finance_accounting(action text,args jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$ select pintart_private.finance_accounting(action,args) $$;
revoke all on function public.pintart_finance_accounting(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.pintart_finance_accounting(text,jsonb) to authenticated;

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
  'academy_payment_adjustments',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.academy_payment_adjustments t),'[]'::jsonb),
  'finance_evidence',coalesce((select jsonb_agg(pintart_private.finance_evidence_record(t,p) order by t.id) from pintart_private.finance_evidence t),'[]'::jsonb),
  'finance_export_events',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.finance_export_events t),'[]'::jsonb)
 );
 -- Preserve compatibility for the currently deployed v4 UI while no v5
 -- records exist. Once new records exist, never silently omit them.
 if jsonb_array_length(records->'finance_evidence')>0 or jsonb_array_length(records->'finance_export_events')>0 then
 backup_version:=9;
 else
 records:=records-'finance_evidence'-'finance_export_events';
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

