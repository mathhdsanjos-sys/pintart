-- Use the existing authenticated write and existing one-use dispatch challenge.
-- pg_net sends the request only after the write commits. A contended worker
-- row never blocks the booking save; the existing ten-minute cycle is fallback.
create function pintart_private.kick_daily_after_closure(prior jsonb)
returns void language plpgsql
set search_path to ''
as $function$
declare d date:=(now() at time zone 'America/Sao_Paulo')::date;
 cfg pintart_private.relationship_daily_config%rowtype;
 st pintart_private.email_transport_state%rowtype;
 rid uuid;
begin
 if not pintart_private.daily_report_ready(d) then return;end if;
 if exists(select 1 from jsonb_array_elements(coalesce(prior->'appointments','[]'::jsonb)) a where a->>'completedAt'=d::text and a->>'status'='Concluído')
 and not exists(select 1 from jsonb_array_elements(coalesce(prior->'appointments','[]'::jsonb)) a where a->>'date'=d::text and a->>'status' in ('Pendente','Confirmado')) then return;end if;
 select * into strict cfg from pintart_private.relationship_daily_config where id=1;
 if not cfg.enabled or not cfg.email_enabled or cfg.email_recipient is distinct from 'pintartesmalteriaa@gmail.com'
  or cfg.updated_by is null or d<cfg.start_on
  or exists(select 1 from pintart_core.document_properties where section='settings' and property='emailAutomation' and value='false'::jsonb) then return;end if;
 select id into rid from pintart_private.relationship_daily_reports where report_date=d and automatic;
 if found and not exists(select 1 from pintart_private.email_test_outbox e where e.report_id=rid
   and e.kind='daily_summary' and e.status='queued' and e.expires_at>now() and e.recipient='pintartesmalteriaa@gmail.com') then return;end if;
 -- Lock order: worker can hold this row while awaiting state_head. Never wait.
 select * into strict st from pintart_private.email_transport_state where id=1 for update nowait;
 if not st.enabled or not st.provider_configured or (st.consumed_at is null and st.expires_at>now()) then return;end if;
 perform pintart_private.email_transport_tick();
end $function$;
revoke all on function pintart_private.kick_daily_after_closure(jsonb) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION pintart_private.queue_daily_summary_email()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare cfg pintart_private.relationship_daily_config%rowtype;
begin
 -- Every newly generated daily report retains its historical projection even
 -- when manual or email is paused. Do not fabricate snapshots for older rows.
 insert into pintart_private.relationship_daily_pdf(report_id,snapshot)
 values(new.id,pintart_private.daily_attendance_snapshot(pintart_core.reconstruct_state(),new.report_date,new.source_version))
 on conflict(report_id) do nothing;
 if not new.automatic then return new;end if;
 select * into strict cfg from pintart_private.relationship_daily_config where id=1;
 if cfg.enabled and cfg.email_enabled and cfg.email_recipient='pintartesmalteriaa@gmail.com' and cfg.updated_by is not null and exists(select 1 from pintart_private.email_transport_state where id=1 and enabled) then
  insert into pintart_private.email_test_outbox(kind,recipient,requested_by,report_id,expires_at) values('daily_summary',cfg.email_recipient,cfg.updated_by,new.id,(new.report_date+2)::timestamp at time zone 'America/Sao_Paulo') on conflict do nothing;
 end if;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.relationship_admin(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); notice_row pintart_private.relationship_notices%rowtype; client_row pintart_core.clients%rowtype; rows jsonb; rid uuid; d date; cfg pintart_private.relationship_daily_config%rowtype; msg jsonb; template text; service_name text; history_from date; history_to date; history_offset integer:=0; history_total bigint; latest jsonb; snapshot jsonb;
begin
 if uid is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501';end if;
 if action='refresh' then perform pintart_private.relationship_refresh();action:='list';end if;
 if action='list' then
  select coalesce(jsonb_agg(x order by (x->>'created_at')::timestamptz desc),'[]'::jsonb) into rows
   from (select jsonb_build_object('id',n.id,'kind',n.kind,'label',c.name,'created_at',n.created_at,'expires_at',n.expires_at,'read_at',n.read_at,'manual_sent_at',n.manual_sent_at,'manual_dismissed_at',n.manual_dismissed_at,
    'active',pintart_private.relationship_notice_valid(n),'whatsapp_allowed',n.kind not in ('birthday','post_application','retention') and c.consent and coalesce(c.phone,'')~'^\+55[0-9]{10,11}$')||pintart_private.relationship_message(n) x
    from pintart_private.relationship_notices n join pintart_core.clients c on c.id=n.client_id where n.created_at>=now()-interval '90 days'
    order by (n.manual_sent_at is null and n.manual_dismissed_at is null and pintart_private.relationship_notice_valid(n)) desc,n.created_at desc limit 250) z;
  return jsonb_build_object('rows',rows);
 elsif action in ('preview','sent','dismiss') then
  rid:=(args->>'id')::uuid;select * into notice_row from pintart_private.relationship_notices where id=rid for update;
  if not found or notice_row.manual_sent_at is not null or notice_row.manual_dismissed_at is not null then raise exception 'Contato já tratado ou indisponível.' using errcode='22023';end if;
  if action='dismiss' then update pintart_private.relationship_notices set manual_dismissed_at=now(),manual_dismissed_by=uid where id=rid;return jsonb_build_object('ok',true);end if;
  if notice_row.kind in ('birthday','post_application','retention') then raise exception 'Use a fila de pós-venda para esse contato.' using errcode='22023';end if;
  select * into client_row from pintart_core.clients where id=notice_row.client_id;
  if not found or not client_row.consent or coalesce(client_row.phone,'')!~'^\+55[0-9]{10,11}$' or not pintart_private.relationship_notice_valid(notice_row) then raise exception 'Contato não autorizado, expirado ou substituído.' using errcode='22023';end if;
  if notice_row.kind in ('maintenance_7d','maintenance_due','maintenance_3d','payment_due') and ((now() at time zone 'America/Sao_Paulo')::time<coalesce((select (value #>> '{}')::time from pintart_core.document_properties where section='settings' and property='careStart'),'09:00'::time) or (now() at time zone 'America/Sao_Paulo')::time>=coalesce((select (value #>> '{}')::time from pintart_core.document_properties where section='settings' and property='careEnd'),'18:00'::time)) then raise exception 'Contato fora da janela de relacionamento.' using errcode='22023';end if;
  if action='preview' then
    msg:=pintart_private.relationship_message(notice_row);
    if notice_row.kind in ('reminder_24h','reminder_2h','maintenance_7d','maintenance_due','maintenance_3d') then
      select left(attributes->>'text',2000) into template from pintart_core.flex_records where collection='rules' and row_id=case when notice_row.kind like 'reminder_%' then 'r1' else 'r2' end;
      select sv.name into service_name from pintart_core.appointments ap join pintart_core.services sv on sv.id=ap.service_id where ap.id=notice_row.subject_id;
      if coalesce(trim(template),'')<>'' then
        template:=replace(replace(replace(replace(template,'{{nome_cliente}}',split_part(client_row.name,' ',1)),'{{data}}',to_char(coalesce(notice_row.slot::date,notice_row.due_on),'DD/MM/YYYY')),'{{horario}}',coalesce(to_char(notice_row.slot,'HH24:MI'),'')),'{{procedimento}}',coalesce(service_name,'manutenção'));
        msg:=msg||jsonb_build_object('message',template||E'\n\n'||(msg->>'message'));
      end if;
    end if;
    return jsonb_build_object('phone',client_row.phone,'label',client_row.name)||msg;
  end if;
  if args->'confirmed' is distinct from 'true'::jsonb then raise exception 'Confirme somente após o envio manual.' using errcode='22023';end if;
  update pintart_private.relationship_notices set manual_sent_at=now(),manual_sent_by=uid where id=rid;return jsonb_build_object('ok',true);
 elsif action='daily_config' then
  if jsonb_typeof(args->'enabled') is distinct from 'boolean' then raise exception 'Configuração inválida.' using errcode='22023';end if;
  update pintart_private.relationship_daily_config set enabled=(args->>'enabled')::boolean,updated_at=now(),updated_by=uid where id=1;
  action:='daily_list';
 elsif action='daily_generate' then
  d:=(args->>'date')::date;perform pintart_private.relationship_report(d,false);action:='daily_list';
 end if;
 if action='daily_detail' then
  if coalesce(args->>'id','') !~ '^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$' then raise exception 'Resumo inválido.' using errcode='22023';end if;
  rid:=(args->>'id')::uuid;
  select to_jsonb(r),pdf.snapshot into latest,snapshot from pintart_private.relationship_daily_reports r
   left join pintart_private.relationship_daily_pdf pdf on pdf.report_id=r.id where r.id=rid;
  if not found then raise exception 'Resumo não localizado.' using errcode='22023';end if;
  return jsonb_build_object('row',latest,'snapshot',snapshot);
 end if;
 if action='daily_list' then
  if coalesce(args->>'from','')<>'' then
   if args->>'from' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Data inicial inválida.' using errcode='22023';end if;
   history_from:=(args->>'from')::date;
  end if;
  if coalesce(args->>'to','')<>'' then
   if args->>'to' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Data final inválida.' using errcode='22023';end if;
   history_to:=(args->>'to')::date;
  end if;
  if history_from>history_to or history_from>(now() at time zone 'America/Sao_Paulo')::date
   or history_to>(now() at time zone 'America/Sao_Paulo')::date then raise exception 'Período inválido.' using errcode='22023';end if;
  if coalesce(args->>'offset','0') !~ '^[0-9]{1,7}$' then raise exception 'Página inválida.' using errcode='22023';end if;
  history_offset:=coalesce((args->>'offset')::int,0);
  if history_offset>1000000 then raise exception 'Página inválida.' using errcode='22023';end if;
  select * into strict cfg from pintart_private.relationship_daily_config where id=1;
  select count(*) into history_total from pintart_private.relationship_daily_reports r
   where (history_from is null or r.report_date>=history_from) and (history_to is null or r.report_date<=history_to);
  select coalesce(jsonb_agg(to_jsonb(r) order by r.report_date desc,r.generated_at desc,r.id desc),'[]'::jsonb) into rows
   from (select r.*,exists(select 1 from pintart_private.relationship_daily_pdf pdf where pdf.report_id=r.id) pdf_available
    from pintart_private.relationship_daily_reports r
    where (history_from is null or r.report_date>=history_from) and (history_to is null or r.report_date<=history_to)
    order by r.report_date desc,r.generated_at desc,r.id desc limit 30 offset history_offset) r;
  select to_jsonb(r) into latest from pintart_private.relationship_daily_reports r order by r.report_date desc,r.generated_at desc,r.id desc limit 1;
  return jsonb_build_object('enabled',cfg.enabled,'mode','after_last_appointment','time',to_char(cfg.report_at,'HH24:MI'),'rows',rows,'latest',latest,'history_total',history_total,'history_offset',history_offset,'history_limit',30,
  'today_pending',(select count(*) from pintart_core.appointments a where a.appointment_date=(now() at time zone 'America/Sao_Paulo')::date and a.status in ('Pendente','Confirmado')),
  'today_completed',(select count(*) from pintart_core.appointments a where a.completed_at=(now() at time zone 'America/Sao_Paulo')::date and a.status='Concluído'),
  'health',pintart_private.daily_report_health(),
  'today_generated',exists(select 1 from pintart_private.relationship_daily_reports r where r.report_date=(now() at time zone 'America/Sao_Paulo')::date and r.automatic),'email_enabled',cfg.email_enabled,'email_recipient',cfg.email_recipient,
  'email_test_recipients',coalesce((select jsonb_agg(distinct t.recipient) from pintart_private.email_test_outbox t where t.kind='test' and t.status='accepted' and t.recipient='pintartesmalteriaa@gmail.com' and t.completed_at>now()-interval '7 days'),'[]'::jsonb),
  'email_events',coalesce((select jsonb_agg(jsonb_build_object('report_id',t.report_id,'status',t.status,'created_at',t.created_at,'attempted_at',t.attempted_at,'completed_at',t.completed_at,'expires_at',t.expires_at) order by t.created_at desc) from (select e.* from pintart_private.email_test_outbox e where e.kind='daily_summary' and exists(select 1 from jsonb_array_elements(rows) x where (x->>'id')::uuid=e.report_id) order by e.created_at desc) t),'[]'::jsonb));
 end if;
 raise exception 'Operação inválida.' using errcode='22023';
end $function$;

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
 perform pintart_private.validate_care_payload(new.payload,prior);
 perform pintart_private.validate_phone_format(new.payload,prior);
 perform pintart_private.validate_recurring_metadata(new.payload,prior);
 perform pintart_private.validate_finance_transition(new.payload,prior);
 perform pintart_private.validate_fiscal(new.payload);
 perform pintart_private.validate_directory(new.payload,prior);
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
 perform pintart_private.enqueue_care(new.payload,prior);
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from new.payload
 then raise exception 'Falha de integridade relacional.' using errcode='23514';end if;
 new.updated_at:=now();new.updated_by:=(select auth.uid());
 update pintart_private.state_head set version=new.version,updated_at=new.updated_at,updated_by=new.updated_by where id=1;
 insert into pintart_private.audit(version,actor) values(new.version,new.updated_by);
 -- Dispatch is best effort and never jeopardizes the business transaction.
 begin
  perform pintart_private.kick_daily_after_closure(prior);
 exception when others then
  raise warning 'Pintart immediate daily dispatch deferred (SQLSTATE %)',SQLSTATE;
 end;
 return new;
end $function$;
