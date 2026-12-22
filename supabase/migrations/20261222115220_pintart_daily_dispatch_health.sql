-- Non-exposed read-only operational diagnostics; called only by the existing
-- MFA-protected administrative relationship RPC. No recipients, message bodies,
-- database error text, SQL commands, credential or token fields are returned.
create function pintart_private.daily_report_health()
returns jsonb
language sql stable
set search_path to ''
as $function$
 select jsonb_build_object(
  'transport_enabled',coalesce((select enabled from pintart_private.email_transport_state where id=1),false),
  'provider_configured',coalesce((select provider_configured from pintart_private.email_transport_state where id=1),false),
  'last_checked_at',(select last_checked_at from pintart_private.email_transport_state where id=1),
  'global_email_enabled',not exists(select 1 from pintart_core.document_properties where section='settings' and property='emailAutomation' and value='false'::jsonb),
  'attempted_24h',(select count(*) from pintart_private.email_outbox where attempted_at>=now()-interval '24 hours')+
                 (select count(*) from pintart_private.email_test_outbox where attempted_at>=now()-interval '24 hours'),
  'daily_cap',240,
  'jobs',coalesce((select jsonb_object_agg(j.jobname,jsonb_build_object(
    'active',j.active,'last_status',r.status,'last_run_at',r.start_time,
    'succeeded_24h',r24.succeeded,'failed_24h',r24.failed))
   from cron.job j
   left join lateral (select d.status,d.start_time from cron.job_run_details d where d.jobid=j.jobid and d.start_time>=now()-interval '24 hours' order by d.start_time desc limit 1) r on true
   cross join lateral (select count(*) filter(where d.status='succeeded') succeeded,count(*) filter(where d.status='failed') failed
     from cron.job_run_details d where d.jobid=j.jobid and d.start_time>=now()-interval '24 hours') r24
   where j.jobname in ('pintart-email-notifications','pintart-relationship-daily-report')),'{}'::jsonb)
 );
$function$;
revoke all on function pintart_private.daily_report_health() from public,anon,authenticated,service_role;

-- Preserve a queued, unattempted summary until the end of the following local
-- day. No resurrection of expired or terminal messages, no historical re-send.
update pintart_private.email_test_outbox e set expires_at=(d.report_date+2)::timestamp at time zone 'America/Sao_Paulo'
from pintart_private.relationship_daily_reports d,pintart_private.relationship_daily_config cfg
where cfg.id=1 and e.report_id=d.id and e.kind='daily_summary' and e.recipient='pintartesmalteriaa@gmail.com'
 and e.status='queued' and e.attempted_at is null and e.expires_at>now()
 and d.report_date between greatest(cfg.start_on,(now() at time zone 'America/Sao_Paulo')::date-1) and (now() at time zone 'America/Sao_Paulo')::date;

CREATE OR REPLACE FUNCTION pintart_private.queue_daily_summary_email()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare cfg pintart_private.relationship_daily_config%rowtype;
begin
 if not new.automatic then return new;end if;
 select * into strict cfg from pintart_private.relationship_daily_config where id=1;
 if cfg.enabled and cfg.email_enabled and cfg.email_recipient='pintartesmalteriaa@gmail.com' and cfg.updated_by is not null and exists(select 1 from pintart_private.email_transport_state where id=1 and enabled) then
  insert into pintart_private.email_test_outbox(kind,recipient,requested_by,report_id,expires_at) values('daily_summary',cfg.email_recipient,cfg.updated_by,new.id,(new.report_date+2)::timestamp at time zone 'America/Sao_Paulo') on conflict do nothing;
  if cfg.email_recipient='pintartesmalteriaa@gmail.com' then
   insert into pintart_private.relationship_daily_pdf(report_id,snapshot)
   values(new.id,pintart_private.daily_attendance_snapshot(pintart_core.reconstruct_state(),new.report_date,new.source_version))
   on conflict(report_id) do nothing;
  end if;
 end if;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.email_transport_service(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare configured boolean; enabled_now boolean; remaining integer; claimed jsonb; rid uuid; o pintart_private.email_outbox%rowtype; body jsonb; outcome text; status_code integer; testrow pintart_private.email_test_outbox%rowtype; test_ids jsonb; daily_prepared boolean:=false; report_row pintart_private.relationship_daily_reports%rowtype; report_text text; daily_snapshot jsonb;
begin
 -- Grant this RPC to the Edge runtime service role only, never browser roles.
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'Worker only.' using errcode='42501';end if;
 if action='claim' then
   if coalesce(args->>'challenge','')!~'^[a-f0-9]{64}$' or jsonb_typeof(args->'configured') is distinct from 'boolean' then return jsonb_build_object('authorized',false);end if;
   configured:=(args->>'configured')::boolean;
   update pintart_private.email_transport_state set consumed_at=now(),last_checked_at=now(),provider_configured=configured,last_result=case when configured then 'ready' else 'missing_secret' end
   where id=1 and token_hash=sha256(convert_to(args->>'challenge','UTF8')) and expires_at>now() and consumed_at is null
   returning enabled into enabled_now;
   if not found then return jsonb_build_object('authorized',false);end if;
   -- No retries after an ambiguous provider interaction; a committed claim
   -- consumes the event before network I/O, including if the worker crashes.
   update pintart_private.email_outbox set status='unknown',completed_at=now(),reason='worker_interrupted' where status='sending' and attempted_at<now()-interval '15 minutes';
   update pintart_private.email_outbox set status='skipped',completed_at=now(),reason='expired' where status='queued' and expires_at<=now();
   update pintart_private.email_test_outbox set status='unknown',completed_at=now() where status='sending' and attempted_at<now()-interval '15 minutes';
   update pintart_private.email_test_outbox set status='skipped',completed_at=now() where status='queued' and expires_at<=now();
   if not configured then return jsonb_build_object('authorized',true,'ids','[]'::jsonb);end if;
   -- Evaluate and prepare eligible reports in the same dispatch cycle.
   if enabled_now then
     -- A malformed daily snapshot must not stop confirmations, reminders, or receipts.
     -- The independent scheduled daily job still surfaces its own errors in cron.
     begin
       perform pintart_private.relationship_daily_tick();
       daily_prepared:=true;
     exception when others then
       raise warning 'Pintart daily report preparation failed (SQLSTATE %)', SQLSTATE;
     end;
   end if;
   select greatest(0,240-(select count(*) from pintart_private.email_outbox where attempted_at>=now()-interval '24 hours')-(select count(*) from pintart_private.email_test_outbox where attempted_at>=now()-interval '24 hours'))::integer into remaining;
   with picked as (select id from pintart_private.email_test_outbox where status='queued' and ((kind='test' and (not attachment_test or (attachment_test_round=3 and args->'attachment_combined'='true'::jsonb))) or (kind='daily_summary' and enabled_now and daily_prepared and recipient='pintartesmalteriaa@gmail.com'
     and args->'daily_pdf'='true'::jsonb
     and exists(select 1 from pintart_private.relationship_daily_config cfg where cfg.id=1 and cfg.enabled and cfg.email_enabled and cfg.email_recipient='pintartesmalteriaa@gmail.com')
     and exists(select 1 from pintart_private.relationship_daily_pdf pdf join pintart_private.relationship_daily_reports dr on dr.id=pdf.report_id
      where pdf.report_id=email_test_outbox.report_id and pintart_private.daily_report_ready(dr.report_date))) or (kind='receipt' and enabled_now and args->'receipt_pdf'='true'::jsonb)) order by case when kind='test' then 0 else 1 end,created_at limit least(remaining,3) for update skip locked),
   claimed_tests as (update pintart_private.email_test_outbox x set status='sending',attempted_at=now() from picked where x.id=picked.id returning x.id)
   select coalesce(jsonb_agg(id),'[]'::jsonb) into test_ids from claimed_tests;
   if not enabled_now then return jsonb_build_object('authorized',true,'ids',test_ids);end if;
   if exists(select 1 from pintart_core.document_properties where section='settings' and property='emailAutomation' and value='false'::jsonb) then return jsonb_build_object('authorized',true,'ids',test_ids);end if;
   perform 1 from pintart_private.state_head where id=1 for share;
   perform pintart_private.enqueue_timed_emails();
   remaining:=greatest(0,remaining-jsonb_array_length(test_ids));
   with picked as (select id from pintart_private.email_outbox where status='queued' and scheduled_at<=now() order by case when kind in ('confirmation','cancellation','reschedule') then 0 else 1 end,scheduled_at,created_at limit least(remaining,10-jsonb_array_length(test_ids)) for update skip locked),
   claimed_rows as (update pintart_private.email_outbox x set status='sending',attempted_at=now() from picked where x.id=picked.id returning x.id)
   select coalesce(jsonb_agg(id),'[]'::jsonb) into claimed from claimed_rows;
   return jsonb_build_object('authorized',true,'ids',test_ids||claimed);
 end if;
 rid:=(args->>'id')::uuid;
 select * into testrow from pintart_private.email_test_outbox where id=rid and status='sending' for update;
 if found then
   if action='payload' then
     if testrow.expires_at<=now() then update pintart_private.email_test_outbox set status='skipped',completed_at=now() where id=rid;return jsonb_build_object('ok',false);end if;
     if testrow.attachment_test then
       if testrow.recipient<>'pintartesmalteriaa@gmail.com' or testrow.attachment_test_round<>3 then return jsonb_build_object('ok',false);end if;
       return jsonb_build_object('ok',true,'attachment_test',true,'attachment_test_round',3,'payload',jsonb_build_object(
         'sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
         'to',jsonb_build_array(jsonb_build_object('email',testrow.recipient)),
         'subject','Pintart | TESTE FICTÍCIO PDF único',
         'textContent','Teste autorizado pela administração: um PDF único fictício, sem dados reais ou valor fiscal e financeiro.',
         'tags',jsonb_build_array('pintart-attachment-test'),'headers',jsonb_build_object('idempotencyKey',rid::text)));
     end if;
     if testrow.kind='accounting_package' then return jsonb_build_object('ok',false);end if;
     if testrow.kind='receipt' then
       return pintart_private.receipt_email_payload(testrow);
     end if;
     if testrow.kind='daily_summary' then
       if testrow.recipient<>'pintartesmalteriaa@gmail.com' or not exists(select 1 from pintart_private.relationship_daily_config cfg join pintart_private.email_transport_state st on st.id=1 where cfg.id=1 and cfg.enabled and cfg.email_enabled and cfg.email_recipient=testrow.recipient and st.enabled) or exists(select 1 from pintart_core.document_properties where section='settings' and property='emailAutomation' and value='false'::jsonb) then
         update pintart_private.email_test_outbox set status='skipped',completed_at=now() where id=rid;return jsonb_build_object('ok',false);
       end if;
       select * into strict report_row from pintart_private.relationship_daily_reports where id=testrow.report_id;
       perform 1 from pintart_private.state_head where id=1 for share;
       -- An appointment added or changed between claim and payload cannot cause
       -- an early or stale email. No provider call has occurred, so safely requeue.
       if not pintart_private.daily_report_ready(report_row.report_date)
        or (select version from pintart_private.state_head where id=1) is distinct from report_row.source_version then
         update pintart_private.email_test_outbox set status='queued',attempted_at=null where id=rid;
         return jsonb_build_object('ok',false);
       end if;
       report_text:='Pintart Esmalteria — Resumo gerencial de '||to_char(report_row.report_date,'DD/MM/YYYY')||E'\n\nAtendimentos concluídos: '||coalesce(report_row.summary->>'completed','0')||E'\nFaltas: '||coalesce(report_row.summary->>'no_show','0')||E'\nCancelamentos: '||coalesce(report_row.summary->>'cancellations','0')||E'\nServiços brutos: R$ '||replace(to_char((report_row.summary->>'gross')::numeric,'FM999999990.00'),'.',',')||E'\nDescontos: R$ '||replace(to_char((report_row.summary->>'discount')::numeric,'FM999999990.00'),'.',',')||E'\nServiços líquidos: R$ '||replace(to_char((report_row.summary->>'net_services')::numeric,'FM999999990.00'),'.',',')||E'\nRecebido em caixa: R$ '||replace(to_char((report_row.summary->>'received')::numeric,'FM999999990.00'),'.',',')||E'\nCursos (incluídos no caixa): R$ '||replace(to_char((report_row.summary->>'course_received')::numeric,'FM999999990.00'),'.',',')||E'\nSaídas pagas: R$ '||replace(to_char((report_row.summary->>'paid')::numeric,'FM999999990.00'),'.',',')||E'\nSaldo: R$ '||replace(to_char((report_row.summary->>'balance')::numeric,'FM999999990.00'),'.',',');
       report_text:=report_text||E'\n\nPor forma de pagamento:\n'||coalesce((select string_agg(m->>'method'||': recebido R$ '||replace(to_char((m->>'received')::numeric,'FM999999990.00'),'.',',')||' / pago R$ '||replace(to_char((m->>'paid')::numeric,'FM999999990.00'),'.',','),E'\n') from jsonb_array_elements(report_row.summary->'methods') m),'Nenhuma movimentação')||E'\n\nRelatório gerencial gerado após o encerramento dos atendimentos do dia. Consulte o painel para ajustes posteriores. Não é fechamento fiscal.';
       -- The snapshot was frozen in the same transaction as the report.
       select pdf.snapshot into daily_snapshot from pintart_private.relationship_daily_pdf pdf where pdf.report_id=testrow.report_id;
       if found and testrow.recipient='pintartesmalteriaa@gmail.com' then
         return jsonb_build_object('ok',true,'daily_pdf',daily_snapshot,'payload',jsonb_build_object(
           'sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
           'to',jsonb_build_array(jsonb_build_object('email',testrow.recipient)),
           'subject','Pintart | Resumo diário '||to_char(report_row.report_date,'DD/MM/YYYY'),
           'textContent',report_text||E'\n\nSegue um único PDF confidencial com atendimentos em ordem de horário e relação de recibos do dia.',
           'tags',jsonb_build_array('pintart-resumo-diario','pintart-resumo-diario-pdf'),
           'headers',jsonb_build_object('idempotencyKey',rid::text)));
       end if;
       update pintart_private.email_test_outbox set status='skipped',completed_at=now() where id=rid;return jsonb_build_object('ok',false);
     end if;
     return jsonb_build_object('ok',true,'payload',jsonb_build_object('sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),'replyTo',jsonb_build_object('email','pintartesmalteriaa@gmail.com'),'to',jsonb_build_array(jsonb_build_object('email',testrow.recipient)),'subject','Pintart | Teste de notificações','textContent','Esta é uma mensagem de teste solicitada pela administração da Pintart. Nenhum dado de cliente foi incluído.','htmlContent','<html lang="pt-BR"><body style="background:#faf6f0;color:#172a3e;font-family:Arial,sans-serif;padding:28px"><h1 style="font-family:Georgia,serif">Pintart Esmalteria</h1><h2>Teste de notificações</h2><p>Esta é uma mensagem de teste solicitada pela administração da Pintart. Nenhum dado de cliente foi incluído.</p></body></html>','tags',jsonb_build_array('pintart-test'),'headers',jsonb_build_object('idempotencyKey',rid::text)));
   elsif action='finish' then
     outcome:=args->>'outcome';status_code:=(args->>'status_code')::integer;
     if coalesce(outcome,'') not in ('accepted','failed','unknown') or (outcome='accepted' and coalesce(status_code,0) not between 200 and 299) or (outcome='failed' and coalesce(status_code,0) not between 400 and 499) then raise exception 'Invalid provider result.' using errcode='22023';end if;
     update pintart_private.email_test_outbox set status=outcome,completed_at=now(),http_status=status_code where id=rid;
     return jsonb_build_object('ok',true);
   end if;
   raise exception 'Invalid test operation.' using errcode='22023';
 end if;
 select * into o from pintart_private.email_outbox where id=rid and status='sending' and request_id is null for update;
 if not found then return jsonb_build_object('ok',false);end if;
 if action='payload' then
   perform 1 from pintart_private.state_head where id=1 for share;
   select enabled into enabled_now from pintart_private.email_transport_state where id=1;
   if enabled_now and not exists(select 1 from pintart_core.document_properties where section='settings' and property='emailAutomation' and value='false'::jsonb) and (o.kind not like 'reminder_%' or pintart_private.relationship_rule('r1')) and (o.kind not like 'maintenance_%' or pintart_private.relationship_rule('r2')) then body:=pintart_private.email_payload(o);end if;
   if body is null then update pintart_private.email_outbox set status='skipped',completed_at=now(),reason='not_eligible_or_stale' where id=rid;return jsonb_build_object('ok',false);end if;
   return jsonb_build_object('ok',true,'payload',body);
 elsif action='finish' then
   outcome:=args->>'outcome';status_code:=(args->>'status_code')::integer;
   if coalesce(outcome,'') not in ('accepted','failed','unknown') or (outcome='accepted' and coalesce(status_code,0) not between 200 and 299) or (outcome='failed' and coalesce(status_code,0) not between 400 and 499) then raise exception 'Invalid provider result.' using errcode='22023';end if;
   update pintart_private.email_outbox set status=outcome,completed_at=now(),http_status=status_code,reason=case when outcome='accepted' then null when outcome='failed' then 'provider_rejected' else 'ambiguous_response' end where id=rid;
   return jsonb_build_object('ok',true);
 end if;
 raise exception 'Invalid worker operation.' using errcode='22023';
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.relationship_admin(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); notice_row pintart_private.relationship_notices%rowtype; client_row pintart_core.clients%rowtype; rows jsonb; rid uuid; d date; cfg pintart_private.relationship_daily_config%rowtype; msg jsonb; template text; service_name text;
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
 if action='daily_list' then
  select * into strict cfg from pintart_private.relationship_daily_config where id=1;
  select coalesce(jsonb_agg(to_jsonb(r) order by r.report_date desc,r.generated_at desc),'[]'::jsonb) into rows from (select * from pintart_private.relationship_daily_reports order by report_date desc,generated_at desc limit 60) r;
  return jsonb_build_object('enabled',cfg.enabled,'mode','after_last_appointment','time',to_char(cfg.report_at,'HH24:MI'),'rows',rows,
  'today_pending',(select count(*) from pintart_core.appointments a where a.appointment_date=(now() at time zone 'America/Sao_Paulo')::date and a.status in ('Pendente','Confirmado')),
  'today_completed',(select count(*) from pintart_core.appointments a where a.completed_at=(now() at time zone 'America/Sao_Paulo')::date and a.status='Concluído'),
  'health',pintart_private.daily_report_health(),
  'today_generated',exists(select 1 from pintart_private.relationship_daily_reports r where r.report_date=(now() at time zone 'America/Sao_Paulo')::date and r.automatic),'email_enabled',cfg.email_enabled,'email_recipient',cfg.email_recipient,
  'email_test_recipients',coalesce((select jsonb_agg(distinct t.recipient) from pintart_private.email_test_outbox t where t.kind='test' and t.status='accepted' and t.recipient='pintartesmalteriaa@gmail.com' and t.completed_at>now()-interval '7 days'),'[]'::jsonb),
  'email_events',coalesce((select jsonb_agg(jsonb_build_object('report_id',t.report_id,'status',t.status,'created_at',t.created_at,'attempted_at',t.attempted_at,'completed_at',t.completed_at,'expires_at',t.expires_at) order by t.created_at desc) from (select * from pintart_private.email_test_outbox where kind='daily_summary' order by created_at desc limit 60) t),'[]'::jsonb));
 end if;
 raise exception 'Operação inválida.' using errcode='22023';
end $function$;
