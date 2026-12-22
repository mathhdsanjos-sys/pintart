-- Explicit administrative receipt requests; use the existing capped outbox and worker.
-- No client data, secrets or document bytes are stored in the cron HTTP queue.
alter table pintart_private.email_test_outbox drop constraint email_test_outbox_kind_check, drop constraint email_admin_kind_report;
alter table pintart_private.email_test_outbox add column receipt_id uuid references pintart_private.receipts(id);
alter table pintart_private.email_test_outbox add constraint email_test_outbox_kind_check check(kind in ('test','daily_summary','receipt')),
 add constraint email_admin_kind_report check(
 (kind='test' and report_id is null and receipt_id is null) or
 (kind='daily_summary' and report_id is not null and receipt_id is null) or
 (kind='receipt' and report_id is null and receipt_id is not null));
create index email_receipt_history on pintart_private.email_test_outbox(receipt_id,created_at desc) where kind='receipt';
-- Failed/skipped requests may be explicitly retried. An accepted or ambiguous
-- delivery must never be automatically repeated, including across devices.
create unique index email_receipt_no_duplicate on pintart_private.email_test_outbox(receipt_id)
 where kind='receipt' and status in ('queued','sending','accepted','unknown');

create function pintart_private.receipt_email(action text,rid uuid,expected_email text default null,confirmed boolean default false) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r pintart_private.receipts%rowtype; c pintart_core.clients%rowtype; target text; eid uuid;
begin
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then
  raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';
 end if;
 if action is null or action not in ('history','queue') or rid is null then raise exception 'Operação inválida.' using errcode='22023';end if;
 select * into r from pintart_private.receipts where id=rid;
 if not found then raise exception 'Recibo não encontrado.' using errcode='22023';end if;
 if action='queue' then
  if confirmed is distinct from true then raise exception 'Confirme o envio do PDF e o destinatário.' using errcode='22023';end if;
  perform pg_advisory_xact_lock(hashtextextended(rid::text,719325));
  perform 1 from pintart_private.state_head where id=1 for share;
  select * into r from pintart_private.receipts where id=rid and voided_at is null for share;
  if not found then raise exception 'Recibo cancelado ou indisponível.' using errcode='22023';end if;
  select * into c from pintart_core.clients where id=r.client_id;
  target:=lower(trim(c.email));
  if not found or c.consent is distinct from true or target is null or length(target) not between 5 and 254
    or target !~ '^[^[:space:]@,;?&#%]+@[^[:space:]@,;?&#%]+\.[^[:space:]@,;?&#%]+$' or target like '%.invalid'
    or target is distinct from lower(trim(expected_email)) then
   raise exception 'Confira o e-mail cadastrado e a autorização de contato da cliente. Reabra o recibo se o cadastro mudou.' using errcode='22023';
  end if;
  if not exists(select 1 from pintart_private.email_transport_state where id=1 and enabled and provider_configured and last_checked_at>now()-interval '30 minutes') then
   raise exception 'O transporte de e-mails está pausado ou indisponível.' using errcode='22023';
  end if;
  -- Idempotent even if the original browser response was lost.
  select id into eid from pintart_private.email_test_outbox where kind='receipt' and receipt_id=rid and status in ('queued','sending','accepted','unknown') limit 1;
  if eid is null then
   insert into pintart_private.email_test_outbox(kind,receipt_id,recipient,requested_by,expires_at)
   values('receipt',rid,target,auth.uid(),now()+interval '12 hours') returning id into eid;
  end if;
 end if;
 return jsonb_build_object('id',eid,'rows',coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'status',t.status,'recipient',t.recipient,'created_at',t.created_at,'completed_at',t.completed_at) order by t.created_at desc) from
 (select * from pintart_private.email_test_outbox where kind='receipt' and receipt_id=rid order by created_at desc limit 20) t),'[]'::jsonb));
end $$;
revoke all on function pintart_private.receipt_email(text,uuid,text,boolean) from public,anon,authenticated,service_role;
grant execute on function pintart_private.receipt_email(text,uuid,text,boolean) to authenticated;
create function public.pintart_receipt_email(action text,rid uuid,expected_email text default null,confirmed boolean default false) returns jsonb
language sql security invoker set search_path='' return pintart_private.receipt_email(action,rid,expected_email,confirmed);
revoke all on function public.pintart_receipt_email(text,uuid,text,boolean) from public,anon,authenticated,service_role;
grant execute on function public.pintart_receipt_email(text,uuid,text,boolean) to authenticated;

-- Called only by the existing service-role-only dispatcher, immediately before
-- provider I/O. Re-read consent, address, active receipt and transport status.
create function pintart_private.receipt_email_payload(o pintart_private.email_test_outbox) returns jsonb
language plpgsql security invoker set search_path='' as $$
declare r pintart_private.receipts%rowtype; c pintart_core.clients%rowtype;
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'Worker only.' using errcode='42501';end if;
 perform 1 from pintart_private.state_head where id=1 for share;
 select * into r from pintart_private.receipts where id=o.receipt_id and voided_at is null;
 if found then select * into c from pintart_core.clients where id=r.client_id;end if;
 if r.id is null or c.id is null or c.consent is distinct from true or lower(trim(c.email)) is distinct from o.recipient
 or o.expires_at<=now() or not exists(select 1 from pintart_private.email_transport_state where id=1 and enabled and provider_configured) then
  update pintart_private.email_test_outbox set status='skipped',completed_at=now() where id=o.id and status='sending';
  return jsonb_build_object('ok',false);
 end if;
 return jsonb_build_object('ok',true,
  'payload',jsonb_build_object('sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
   'replyTo',jsonb_build_object('email','pintartesmalteriaa@gmail.com'),
   'to',jsonb_build_array(jsonb_build_object('email',o.recipient)),
   'subject','Pintart | Seu recibo de pagamento',
   'textContent',E'Olá! Segue em anexo o seu recibo de pagamento da Pintart Esmalteria.\n\nObrigada pela confiança!\nPintart Esmalteria',
   'tags',jsonb_build_array('pintart-recibo'),'headers',jsonb_build_object('idempotencyKey',o.id::text)),
  'receipt_pdf',jsonb_build_object('receipt_no',r.receipt_no::text,'client_name',r.client_name,'service_name',r.service_name,
   'issuer_name',r.issuer_name,'issuer_professional',r.issuer_professional,'issuer_document',r.issuer_document,
   'service_date',r.service_date,'payment_date',r.payment_date,'amount',r.amount,'payment_method',r.payment_method,
   'note',r.note,'issued_at',r.issued_at));
end $$;
revoke all on function pintart_private.receipt_email_payload(pintart_private.email_test_outbox) from public,anon,authenticated,service_role;
-- The outer worker owns this invoker helper and is the only call path.
create or replace function pintart_private.email_transport_service(action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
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
end $$;


