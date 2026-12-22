-- Preserve the existing aggregate daily email and add a single private PDF for the official studio inbox.
-- No new external recipient, cron, public endpoint or paid service.
create table pintart_private.relationship_daily_pdf (
 report_id uuid primary key references pintart_private.relationship_daily_reports(id) on delete cascade,
 snapshot jsonb not null check (jsonb_typeof(snapshot)='object'),
 created_at timestamptz not null default now()
);
alter table pintart_private.relationship_daily_pdf enable row level security;
revoke all on table pintart_private.relationship_daily_pdf from public, anon, authenticated, service_role;

create function pintart_private.daily_attendance_snapshot(p jsonb, report_day date, state_version integer)
returns jsonb language plpgsql stable set search_path to '' as $function$
declare rows jsonb; reportdata jsonb; start_day date:=report_day; end_day date:=report_day;
begin
 select coalesce(jsonb_agg(j order by j->>'date',j->>'id'),'[]') into rows
 from jsonb_array_elements(coalesce(p->'ledger','[]')) j where j->>'date'=report_day::text;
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
   -- Include an independent receipt register, ordered by payment date, not a second cash entry.
   reportdata:=reportdata||jsonb_build_object('receipts',coalesce((
    select jsonb_agg(jsonb_build_object('receipt_no',r.receipt_no::text,'payment_date',r.payment_date,
     'client_name',r.client_name,'service_name',r.service_name,'amount',r.amount,'payment_method',r.payment_method,
     'voided',r.voided_at is not null) order by r.payment_date,r.receipt_no)
    from pintart_private.receipts r where r.payment_date between start_day and end_day
   ),'[]'::jsonb));
 return jsonb_build_object('format','attendance_pdf','from',report_day,'to',report_day,'version',state_version,'payload',reportdata);
end $function$;
revoke all on function pintart_private.daily_attendance_snapshot(jsonb,date,integer) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION pintart_private.queue_daily_summary_email()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare cfg pintart_private.relationship_daily_config%rowtype;
begin
 if not new.automatic then return new;end if;
 select * into strict cfg from pintart_private.relationship_daily_config where id=1;
 if cfg.email_enabled and cfg.email_recipient is not null and cfg.updated_by is not null and exists(select 1 from pintart_private.email_transport_state where id=1 and enabled) then
  insert into pintart_private.email_test_outbox(kind,recipient,requested_by,report_id,expires_at) values('daily_summary',cfg.email_recipient,cfg.updated_by,new.id,now()+interval '12 hours') on conflict do nothing;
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
declare configured boolean; enabled_now boolean; remaining integer; claimed jsonb; rid uuid; o pintart_private.email_outbox%rowtype; body jsonb; outcome text; status_code integer; testrow pintart_private.email_test_outbox%rowtype; test_ids jsonb; report_row pintart_private.relationship_daily_reports%rowtype; report_text text; daily_snapshot jsonb;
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
   with picked as (select id from pintart_private.email_test_outbox where status='queued' and ((kind='test' and (not attachment_test or (attachment_test_round=3 and args->'attachment_combined'='true'::jsonb))) or (kind='daily_summary' and enabled_now and (args->'daily_pdf'='true'::jsonb or not exists(select 1 from pintart_private.relationship_daily_pdf pdf where pdf.report_id=email_test_outbox.report_id))) or (kind='receipt' and enabled_now and args->'receipt_pdf'='true'::jsonb)) order by case when kind='test' then 0 else 1 end,created_at limit least(remaining,3) for update skip locked),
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
       if not exists(select 1 from pintart_private.relationship_daily_config cfg join pintart_private.email_transport_state st on st.id=1 where cfg.id=1 and cfg.email_enabled and cfg.email_recipient=testrow.recipient and st.enabled) or exists(select 1 from pintart_core.document_properties where section='settings' and property='emailAutomation' and value='false'::jsonb) then
         update pintart_private.email_test_outbox set status='skipped',completed_at=now() where id=rid;return jsonb_build_object('ok',false);
       end if;
       select * into strict report_row from pintart_private.relationship_daily_reports where id=testrow.report_id;
       report_text:='Pintart Esmalteria — Resumo gerencial de '||to_char(report_row.report_date,'DD/MM/YYYY')||E'\n\nAtendimentos concluídos: '||coalesce(report_row.summary->>'completed','0')||E'\nFaltas: '||coalesce(report_row.summary->>'no_show','0')||E'\nCancelamentos: '||coalesce(report_row.summary->>'cancellations','0')||E'\nServiços brutos: R$ '||replace(to_char((report_row.summary->>'gross')::numeric,'FM999999990.00'),'.',',')||E'\nDescontos: R$ '||replace(to_char((report_row.summary->>'discount')::numeric,'FM999999990.00'),'.',',')||E'\nServiços líquidos: R$ '||replace(to_char((report_row.summary->>'net_services')::numeric,'FM999999990.00'),'.',',')||E'\nRecebido em caixa: R$ '||replace(to_char((report_row.summary->>'received')::numeric,'FM999999990.00'),'.',',')||E'\nCursos (incluídos no caixa): R$ '||replace(to_char((report_row.summary->>'course_received')::numeric,'FM999999990.00'),'.',',')||E'\nSaídas pagas: R$ '||replace(to_char((report_row.summary->>'paid')::numeric,'FM999999990.00'),'.',',')||E'\nSaldo: R$ '||replace(to_char((report_row.summary->>'balance')::numeric,'FM999999990.00'),'.',',');
       report_text:=report_text||E'\n\nPor forma de pagamento:\n'||coalesce((select string_agg(m->>'method'||': recebido R$ '||replace(to_char((m->>'received')::numeric,'FM999999990.00'),'.',',')||' / pago R$ '||replace(to_char((m->>'paid')::numeric,'FM999999990.00'),'.',','),E'\n') from jsonb_array_elements(report_row.summary->'methods') m),'Nenhuma movimentação')||E'\n\nRelatório gerencial gerado no horário configurado. Consulte o painel para ajustes posteriores. Não é fechamento fiscal.';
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
