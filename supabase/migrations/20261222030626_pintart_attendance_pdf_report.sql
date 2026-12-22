-- Replace routine ZIP mail with a minimal attendance PDF while retaining historical exports.
alter table pintart_private.finance_export_events drop constraint finance_export_events_format_check;
alter table pintart_private.finance_export_events add constraint finance_export_events_format_check check(format in ('xlsx','monthly_csv','ledger_csv','print','package','attendance_pdf'));

CREATE OR REPLACE FUNCTION pintart_private.finance_accounting(action text, args jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
   if action='prepare' and (args->>'format'='ledger_csv' or (args->>'format'='attendance_pdf' and (args ? 'from' or args ? 'to'))) then
    if coalesce(args->>'from','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or coalesce(args->>'to','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Intervalo inválido.' using errcode='22023';end if;
    start_day:=(args->>'from')::date;end_day:=(args->>'to')::date;
    if end_day<start_day or (args->>'format'='attendance_pdf' and end_day-start_day>366) then raise exception 'Intervalo inválido; para o resumo PDF escolha até 367 dias.' using errcode='22023';end if;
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
  if format is null or format not in ('xlsx','monthly_csv','ledger_csv','print','package','attendance_pdf') then raise exception 'Formato inválido.' using errcode='22023';end if;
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
  elsif format='attendance_pdf' then
   -- Only report-relevant fields; no private notes, contact details, CPF, document
   -- metadata or unrelated client identities. Linked advances/refunds may precede
   -- or follow the completion period; cash totals use the actual ledger date.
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
        ) order by j->>'date',j->>'id') from entries where
          (j->>'type'='Entrada' and (j->>'appointmentId'=a->>'id' or j->>'pixAdvanceFor'=a->>'id'))
          or (j->>'type'='Saída' and exists(select 1 from entries orig
             where orig.j->>'type'='Entrada' and (orig.j->>'appointmentId'=a->>'id' or orig.j->>'pixAdvanceFor'=a->>'id')
               and (j->>'pixRefundFor'=orig.j->>'id' or (j->>'financeAdjustment'='refund' and j->>'relatedEntryId'=orig.j->>'id'))))), '[]')
      ) order by a->>'completedAt',a->>'time',a->>'id') from completed),'[]')
   ) into reportdata;
   events:='[]';available:='[]';month_state:='resumo gerencial';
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
   on conflict do nothing;
  select to_jsonb(x) into rec from pintart_private.finance_export_events x where x.export_id=ex.export_id and x.action<>'prepared';
  return rec;
 end if;
 raise exception 'Ação inválida.' using errcode='22023';
end $function$
;

CREATE OR REPLACE FUNCTION pintart_private.accounting_email(action text, args jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare cfg pintart_private.accounting_email_config%rowtype; transport pintart_private.email_transport_state%rowtype;
  event_row pintart_private.finance_export_events%rowtype; previous pintart_private.email_test_outbox%rowtype;
  uid uuid:=auth.uid(); m date; target text; ver integer; requested_ver integer; eid uuid; count_attempts bigint; result jsonb;
begin
 if uid is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then
  raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501';
 end if;
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>4000 or action is null or action not in ('status','configure','authorize','reserve') then
  raise exception 'Operação inválida.' using errcode='22023';
 end if;
 if coalesce(args->>'month','') !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' or left(args->>'month',4)='0000' then raise exception 'Competência inválida.' using errcode='22023';end if;
 m:=((args->>'month')||'-01')::date;
 if action='configure' then
  if args->'confirmed' is distinct from 'true'::jsonb or jsonb_typeof(args->'enabled') is distinct from 'boolean' then raise exception 'Confirme a autorização do destinatário.' using errcode='22023';end if;
  perform 1 from pintart_private.accounting_email_config where id=1 for update;
  if exists(select 1 from pintart_private.email_test_outbox where kind='accounting_package' and status='sending') then raise exception 'Aguarde a conclusão do envio anterior para alterar o destinatário.' using errcode='22023';end if;
  if args->'enabled'='true'::jsonb then
   target:=lower(trim(args->>'recipient'));
   if target is null or length(target) not between 5 and 254 or target !~ '^[^[:space:]@,;?&#%]+@[^[:space:]@,;?&#%]+\.[^[:space:]@,;?&#%]+$' or target like '%.invalid'
      or target is distinct from lower(trim(args->>'repeat')) then raise exception 'Informe e confirme o mesmo e-mail autorizado.' using errcode='22023';end if;
  else target:=null;end if;
  update pintart_private.accounting_email_config set recipient=target,updated_by=uid,updated_at=now() where id=1;
  action:='status';
 end if;
 select * into strict cfg from pintart_private.accounting_email_config where id=1 for share;
 if action='status' then
  select * into strict transport from pintart_private.email_transport_state where id=1;
  select coalesce(jsonb_agg(z.j order by z.created_at desc,z.id desc),'[]'::jsonb) into result
  from (select o.created_at,o.id,jsonb_build_object('id',o.id,'recipient',o.recipient,'status',o.status,'created_at',o.created_at,'completed_at',o.completed_at,'export_id',x.export_id,'format',x.format,'state_version',x.state_version,'artifact_sha256',x.metadata->>'artifact_sha256','artifact_bytes',x.metadata->'artifact_bytes') j
   from pintart_private.email_test_outbox o join pintart_private.finance_export_events x on x.id=o.accounting_event_id
   where o.kind='accounting_package' and x.period_from=m order by o.created_at desc,o.id desc limit 30) z;
  return jsonb_build_object('recipient',cfg.recipient,'transport_ready',transport.enabled and transport.provider_configured and coalesce(transport.last_checked_at>now()-interval '30 minutes',false),'rows',result,'max_bytes',3145728);
 end if;
 if args->'confirmed' is distinct from 'true'::jsonb or cfg.recipient is null or cfg.updated_by is null or cfg.recipient is distinct from lower(trim(args->>'expected_email')) then
  raise exception 'Confirme o contador autorizado. O destinatário mudou ou não está configurado.' using errcode='22023';end if;
 if coalesce(args->>'version','') !~ '^[0-9]{1,9}$' then raise exception 'Versão inválida.' using errcode='22023';end if;
 requested_ver:=(args->>'version')::integer;
 if action='reserve' then
  -- Identical lock to the scheduled dispatcher; all mail shares one daily cap.
  select * into strict transport from pintart_private.email_transport_state where id=1 for update;
  select version into strict ver from pintart_private.state_head where id=1 for share;
 else
  select * into strict transport from pintart_private.email_transport_state where id=1;
  select version into strict ver from pintart_private.state_head where id=1;
 end if;
 if not (transport.enabled and transport.provider_configured and coalesce(transport.last_checked_at>now()-interval '30 minutes',false)) then raise exception 'O transporte de e-mails está pausado ou indisponível.' using errcode='22023';end if;
 if requested_ver<>ver then raise exception 'Painel desatualizado. Recarregue antes de enviar.' using errcode='40001';end if;
 if action='authorize' then return jsonb_build_object('recipient',cfg.recipient,'ok',true);end if;
 select * into event_row from pintart_private.finance_export_events x
  where x.id=(args->>'event_id')::uuid and x.actor=uid and x.action='generated' and x.format='attendance_pdf' and x.period_from=m and x.period_to=(m+interval '1 month - 1 day')::date
   and x.state_version=ver and x.occurred_at>now()-interval '10 minutes';
 if not found or event_row.metadata->>'artifact_sha256' is distinct from args->>'sha256'
 or coalesce(event_row.metadata->>'artifact_bytes','') !~ '^[0-9]{1,9}$'
 or (event_row.metadata->>'artifact_bytes')::bigint not between 1 and 3145728
 or event_row.metadata->'artifact_bytes' is distinct from args->'size'
 or not exists(select 1 from pintart_private.finance_export_events p where p.export_id=event_row.export_id and p.action='prepared' and p.actor=uid and p.snapshot_hash=event_row.snapshot_hash)
 then raise exception 'O resumo não corresponde a uma exportação recente e auditada.' using errcode='22023';end if;
 select * into previous from pintart_private.email_test_outbox o where o.kind='accounting_package' and o.recipient=cfg.recipient
  and o.accounting_snapshot_hash=event_row.snapshot_hash and o.status in ('sending','accepted','unknown') limit 1;
 if found then return jsonb_build_object('send',false,'id',previous.id,'status',previous.status);end if;
 select (select count(*) from pintart_private.email_outbox where attempted_at>=now()-interval '24 hours')+
 (select count(*) from pintart_private.email_test_outbox where attempted_at>=now()-interval '24 hours') into count_attempts;
 if count_attempts>=240 then raise exception 'Limite preventivo de e-mails atingido. Tente outro dia.' using errcode='22023';end if;
 insert into pintart_private.email_test_outbox(kind,recipient,requested_by,status,attempted_at,expires_at,accounting_event_id,accounting_snapshot_hash)
 values('accounting_package',cfg.recipient,uid,'sending',now(),now()+interval '15 minutes',event_row.id,event_row.snapshot_hash) returning id into eid;
 return jsonb_build_object('send',true,'id',eid,'status','sending','recipient',cfg.recipient);
end $function$
;

