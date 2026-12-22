-- Administrative accounting mail: the server builds the attachment from
-- the existing audited finance snapshot. No archive is persisted or exposed.
create table pintart_private.accounting_email_config(
 id integer primary key check(id=1), recipient text, updated_by uuid, updated_at timestamptz not null default now(),
 check(recipient is null or (updated_by is not null and recipient=lower(trim(recipient)) and length(recipient) between 5 and 254))
);
insert into pintart_private.accounting_email_config(id) values(1);
alter table pintart_private.accounting_email_config enable row level security;
revoke all on pintart_private.accounting_email_config from public,anon,authenticated,service_role;

alter table pintart_private.email_test_outbox drop constraint email_test_outbox_kind_check, drop constraint email_admin_kind_report;
alter table pintart_private.email_test_outbox
 add column accounting_event_id uuid references pintart_private.finance_export_events(id),
 add column accounting_snapshot_hash text check(accounting_snapshot_hash is null or accounting_snapshot_hash ~ '^[a-f0-9]{64}$');
alter table pintart_private.email_test_outbox
 add constraint email_test_outbox_kind_check check(kind in ('test','daily_summary','receipt','accounting_package')),
 add constraint email_admin_kind_report check(
 (kind='test' and report_id is null and receipt_id is null and accounting_event_id is null and accounting_snapshot_hash is null) or
 (kind='daily_summary' and report_id is not null and receipt_id is null and accounting_event_id is null and accounting_snapshot_hash is null) or
 (kind='receipt' and report_id is null and receipt_id is not null and accounting_event_id is null and accounting_snapshot_hash is null) or
 (kind='accounting_package' and report_id is null and receipt_id is null and accounting_event_id is not null and accounting_snapshot_hash is not null and status<>'queued'));
create unique index email_accounting_same_snapshot on pintart_private.email_test_outbox(recipient,accounting_snapshot_hash)
 where kind='accounting_package' and status in ('sending','accepted','unknown');
create index email_accounting_event on pintart_private.email_test_outbox(accounting_event_id) where kind='accounting_package';

create function pintart_private.accounting_email(action text,args jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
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
  from (select o.created_at,o.id,jsonb_build_object('id',o.id,'recipient',o.recipient,'status',o.status,'created_at',o.created_at,'completed_at',o.completed_at,'export_id',x.export_id,'state_version',x.state_version,'artifact_sha256',x.metadata->>'artifact_sha256','artifact_bytes',x.metadata->'artifact_bytes') j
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
  where x.id=(args->>'event_id')::uuid and x.actor=uid and x.action='generated' and x.format='package' and x.period_from=m
   and x.state_version=ver and x.occurred_at>now()-interval '10 minutes';
 if not found or event_row.metadata->>'artifact_sha256' is distinct from args->>'sha256'
 or coalesce(event_row.metadata->>'artifact_bytes','') !~ '^[0-9]{1,9}$'
 or (event_row.metadata->>'artifact_bytes')::bigint not between 1 and 3145728
 or event_row.metadata->'artifact_bytes' is distinct from args->'size'
 or not exists(select 1 from pintart_private.finance_export_events p where p.export_id=event_row.export_id and p.action='prepared' and p.actor=uid and p.snapshot_hash=event_row.snapshot_hash)
 then raise exception 'O pacote não corresponde a uma exportação recente e auditada.' using errcode='22023';end if;
 select * into previous from pintart_private.email_test_outbox o where o.kind='accounting_package' and o.recipient=cfg.recipient
  and o.accounting_snapshot_hash=event_row.snapshot_hash and o.status in ('sending','accepted','unknown') limit 1;
 if found then return jsonb_build_object('send',false,'id',previous.id,'status',previous.status);end if;
 select (select count(*) from pintart_private.email_outbox where attempted_at>=now()-interval '24 hours')+
 (select count(*) from pintart_private.email_test_outbox where attempted_at>=now()-interval '24 hours') into count_attempts;
 if count_attempts>=240 then raise exception 'Limite preventivo de e-mails atingido. Tente outro dia.' using errcode='22023';end if;
 insert into pintart_private.email_test_outbox(kind,recipient,requested_by,status,attempted_at,expires_at,accounting_event_id,accounting_snapshot_hash)
 values('accounting_package',cfg.recipient,uid,'sending',now(),now()+interval '15 minutes',event_row.id,event_row.snapshot_hash) returning id into eid;
 return jsonb_build_object('send',true,'id',eid,'status','sending','recipient',cfg.recipient);
end $$;
revoke all on function pintart_private.accounting_email(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function pintart_private.accounting_email(text,jsonb) to authenticated;
create function public.pintart_accounting_email(action text,args jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' return pintart_private.accounting_email(action,args);
revoke all on function public.pintart_accounting_email(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.pintart_accounting_email(text,jsonb) to authenticated;

-- The scheduled worker may clear interrupted attempts, but can never claim or
-- produce an accounting attachment. Its existing service-only finish path is reused.
CREATE OR REPLACE FUNCTION pintart_private.email_transport_service(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare configured boolean; enabled_now boolean; remaining integer; claimed jsonb; rid uuid; o pintart_private.email_outbox%rowtype; body jsonb; outcome text; status_code integer; testrow pintart_private.email_test_outbox%rowtype; test_ids jsonb; report_row pintart_private.relationship_daily_reports%rowtype; report_text text;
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
   select greatest(0,240-(select count(*) from pintart_private.email_outbox where attempted_at>=now()-interval '24 hours')-(select count(*) from pintart_private.email_test_outbox where attempted_at>=now()-interval '24 hours'))::integer into remaining;
   with picked as (select id from pintart_private.email_test_outbox where status='queued' and (kind='test' or (kind='daily_summary' and enabled_now) or (kind='receipt' and enabled_now and args->'receipt_pdf'='true'::jsonb)) order by case when kind='test' then 0 else 1 end,created_at limit least(remaining,3) for update skip locked),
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
     if testrow.kind='accounting_package' then return jsonb_build_object('ok',false);end if;
     if testrow.kind='receipt' then
       return pintart_private.receipt_email_payload(testrow);
     end if;
     if testrow.kind='daily_summary' then
       if not exists(select 1 from pintart_private.relationship_daily_config cfg join pintart_private.email_transport_state st on st.id=1 where cfg.id=1 and cfg.email_enabled and cfg.email_recipient=testrow.recipient and st.enabled) or exists(select 1 from pintart_core.document_properties where section='settings' and property='emailAutomation' and value='false'::jsonb) then
         update pintart_private.email_test_outbox set status='skipped',completed_at=now() where id=rid;return jsonb_build_object('ok',false);
       end if;
       select * into strict report_row from pintart_private.relationship_daily_reports where id=testrow.report_id;
       report_text:='Pintart Esmalteria — Resumo gerencial de '||to_char(report_row.report_date,'DD/MM/YYYY')||E'\n\nAtendimentos concluídos: '||coalesce(report_row.summary->>'completed','0')||E'\nFaltas: '||coalesce(report_row.summary->>'no_show','0')||E'\nCancelamentos: '||coalesce(report_row.summary->>'cancellations','0')||E'\nServiços brutos: R$ '||replace(to_char((report_row.summary->>'gross')::numeric,'FM999999990.00'),'.',',')||E'\nDescontos: R$ '||replace(to_char((report_row.summary->>'discount')::numeric,'FM999999990.00'),'.',',')||E'\nServiços líquidos: R$ '||replace(to_char((report_row.summary->>'net_services')::numeric,'FM999999990.00'),'.',',')||E'\nRecebido em caixa: R$ '||replace(to_char((report_row.summary->>'received')::numeric,'FM999999990.00'),'.',',')||E'\nCursos (incluídos no caixa): R$ '||replace(to_char((report_row.summary->>'course_received')::numeric,'FM999999990.00'),'.',',')||E'\nSaídas pagas: R$ '||replace(to_char((report_row.summary->>'paid')::numeric,'FM999999990.00'),'.',',')||E'\nSaldo: R$ '||replace(to_char((report_row.summary->>'balance')::numeric,'FM999999990.00'),'.',',');
       report_text:=report_text||E'\n\nPor forma de pagamento:\n'||coalesce((select string_agg(m->>'method'||': recebido R$ '||replace(to_char((m->>'received')::numeric,'FM999999990.00'),'.',',')||' / pago R$ '||replace(to_char((m->>'paid')::numeric,'FM999999990.00'),'.',','),E'\n') from jsonb_array_elements(report_row.summary->'methods') m),'Nenhuma movimentação')||E'\n\nRelatório gerencial gerado no horário configurado. Consulte o painel para ajustes posteriores. Não é fechamento fiscal.';
       return jsonb_build_object('ok',true,'payload',jsonb_build_object('sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),'to',jsonb_build_array(jsonb_build_object('email',testrow.recipient)),'subject','Pintart | Resumo diário '||to_char(report_row.report_date,'DD/MM/YYYY'),'textContent',report_text,'tags',jsonb_build_array('pintart-resumo-diario'),'headers',jsonb_build_object('idempotencyKey',rid::text)));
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

