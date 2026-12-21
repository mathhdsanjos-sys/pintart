-- Optional owner-only daily summary through the same tested, capped transport.
alter table pintart_private.relationship_daily_config add column email_enabled boolean not null default false, add column email_recipient text;
alter table pintart_private.email_test_outbox add column kind text not null default 'test' check(kind in ('test','daily_summary')), add column report_id uuid references pintart_private.relationship_daily_reports(id);
alter table pintart_private.email_test_outbox add constraint email_admin_kind_report check((kind='test' and report_id is null) or (kind='daily_summary' and report_id is not null));
create unique index email_daily_summary_once on pintart_private.email_test_outbox(report_id) where kind='daily_summary';

create function pintart_private.queue_daily_summary_email() returns trigger
language plpgsql set search_path='' as $$
declare cfg pintart_private.relationship_daily_config%rowtype;
begin
 if not new.automatic then return new;end if;
 select * into strict cfg from pintart_private.relationship_daily_config where id=1;
 if cfg.email_enabled and cfg.email_recipient is not null and cfg.updated_by is not null and exists(select 1 from pintart_private.email_transport_state where id=1 and enabled) then
  insert into pintart_private.email_test_outbox(kind,recipient,requested_by,report_id,expires_at) values('daily_summary',cfg.email_recipient,cfg.updated_by,new.id,now()+interval '12 hours') on conflict do nothing;
 end if;
 return new;
end $$;
revoke all on function pintart_private.queue_daily_summary_email() from public,anon,authenticated,service_role;
create trigger queue_daily_summary_email_trigger after insert on pintart_private.relationship_daily_reports for each row execute function pintart_private.queue_daily_summary_email();

create function pintart_private.daily_summary_email_config(enabled boolean,recipient text,confirmed boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
declare target text:=lower(trim(recipient));
begin
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator obrigatório.' using errcode='42501';end if;
 if enabled is null then raise exception 'Configuração inválida.' using errcode='22023';end if;
 if enabled and (confirmed is distinct from true or target is null or not exists(select 1 from pintart_private.email_test_outbox where kind='test' and status='accepted' and email_test_outbox.recipient=target and completed_at>now()-interval '7 days')) then raise exception 'Receba primeiro um teste nesse endereço e confirme que ele é exclusivamente seu.' using errcode='22023';end if;
 update pintart_private.relationship_daily_config set email_enabled=daily_summary_email_config.enabled,email_recipient=case when daily_summary_email_config.enabled then target else null end,updated_by=auth.uid(),updated_at=now() where id=1;
 update pintart_private.email_test_outbox set status='skipped',completed_at=now() where kind='daily_summary' and status='queued' and (not enabled or email_test_outbox.recipient is distinct from target);
 return jsonb_build_object('ok',true);
end $$;
revoke all on function pintart_private.daily_summary_email_config(boolean,text,boolean) from public,anon,authenticated,service_role;
grant execute on function pintart_private.daily_summary_email_config(boolean,text,boolean) to authenticated;
create function public.pintart_daily_summary_email_config(enabled boolean,recipient text,confirmed boolean) returns jsonb language sql security invoker set search_path='' return pintart_private.daily_summary_email_config(enabled,recipient,confirmed);
revoke all on function public.pintart_daily_summary_email_config(boolean,text,boolean) from public,anon,authenticated,service_role;
grant execute on function public.pintart_daily_summary_email_config(boolean,text,boolean) to authenticated;

create or replace function pintart_private.email_test_request(recipient text, confirmed boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
declare target text:=lower(trim(recipient));rid uuid;
begin
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator obrigatório.' using errcode='42501';end if;
 if confirmed is distinct from true or target is null or length(target) not between 5 and 254 or target !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' or target like '%.invalid' then raise exception 'Confirme um e-mail de teste que você controla.' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('pintart_email_test',0));
 if not exists(select 1 from pintart_private.email_transport_state where id=1 and provider_configured and last_checked_at>now()-interval '30 minutes') then raise exception 'Chave do Brevo ainda não confirmada pelo serviço.' using errcode='22023';end if;
 if (select count(*) from pintart_private.email_test_outbox where kind='test' and created_at>=now()-interval '24 hours')>=3 then raise exception 'Limite de três testes em 24 horas.' using errcode='22023';end if;
 if exists(select 1 from pintart_private.email_test_outbox where kind='test' and status in ('queued','sending') and expires_at>now()) then raise exception 'Aguarde o teste anterior.' using errcode='22023';end if;
 insert into pintart_private.email_test_outbox(recipient,requested_by) values(target,auth.uid()) returning id into rid;
 return jsonb_build_object('id',rid,'status','queued');
end $$;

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
   with picked as (select id from pintart_private.email_test_outbox where status='queued' and (kind='test' or enabled_now) order by case when kind='test' then 0 else 1 end,created_at limit least(remaining,3) for update skip locked),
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
create or replace function pintart_private.email_transport_config(enabled boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
declare s pintart_private.email_transport_state%rowtype;
begin
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator obrigatório.' using errcode='42501';end if;
 if enabled is null then raise exception 'Configuração inválida.' using errcode='22023';end if;
 select * into strict s from pintart_private.email_transport_state where id=1 for update;
 if enabled and (not s.provider_configured or s.last_checked_at is null or s.last_checked_at<now()-interval '30 minutes') then raise exception 'Configure a chave privada do Brevo e aguarde a verificação do worker.' using errcode='22023';end if;
 if enabled and not exists(select 1 from pintart_private.email_test_outbox where kind='test' and status='accepted' and completed_at>now()-interval '7 days') then raise exception 'Primeiro envie um e-mail de teste e confira o recebimento.' using errcode='22023';end if;
 update pintart_private.email_transport_state set enabled=email_transport_config.enabled,updated_at=now(),updated_by=auth.uid() where id=1;
 return jsonb_build_object('enabled',enabled);
end $$;


create or replace function pintart_private.email_status_dispatch() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;s pintart_private.email_transport_state%rowtype;
begin
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Acesso administrativo obrigatório.' using errcode='42501';end if;
 select * into strict s from pintart_private.email_transport_state where id=1;
 return jsonb_build_object('enabled',s.enabled,'configured',s.provider_configured,'last_checked_at',s.last_checked_at,'transport',s.last_result,
 'attempted_today',(select count(*) from pintart_private.email_outbox where attempted_at>=now()-interval '24 hours')+(select count(*) from pintart_private.email_test_outbox where attempted_at>=now()-interval '24 hours'), 'test_accepted_recently',exists(select 1 from pintart_private.email_test_outbox where kind='test' and status='accepted' and completed_at>now()-interval '7 days'), 'tests',coalesce((select jsonb_agg(to_jsonb(t) - 'requested_by' order by t.created_at desc) from (select * from pintart_private.email_test_outbox where kind='test' order by created_at desc limit 10) t),'[]'::jsonb),'daily_cap',240,
 'counts',coalesce((select jsonb_object_agg(status,n) from (select status,count(*) n from pintart_private.email_outbox group by status) q),'{}'::jsonb),
 'events',coalesce((select jsonb_agg(j order by j->>'created_at' desc) from (select jsonb_build_object('kind',o.kind,'status',o.status,'label',coalesce(c.name,'Cadastro indisponível'),'created_at',o.created_at,'reason',o.reason) j from pintart_private.email_outbox o left join pintart_core.clients c on c.id=o.client_id order by o.created_at desc limit 30) z),'[]'::jsonb));
end $$;


create or replace function pintart_private.relationship_admin(action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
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
  if jsonb_typeof(args->'enabled') is distinct from 'boolean' or coalesce(args->>'time','')!~'^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Configuração inválida.' using errcode='22023';end if;
  update pintart_private.relationship_daily_config set enabled=(args->>'enabled')::boolean,report_at=(args->>'time')::time,updated_at=now(),updated_by=uid where id=1;
  action:='daily_list';
 elsif action='daily_generate' then
  d:=(args->>'date')::date;perform pintart_private.relationship_report(d,false);action:='daily_list';
 end if;
 if action='daily_list' then
  select * into strict cfg from pintart_private.relationship_daily_config where id=1;
  select coalesce(jsonb_agg(to_jsonb(r) order by r.report_date desc,r.generated_at desc),'[]'::jsonb) into rows from (select * from pintart_private.relationship_daily_reports order by report_date desc,generated_at desc limit 60) r;
  return jsonb_build_object('enabled',cfg.enabled,'time',to_char(cfg.report_at,'HH24:MI'),'rows',rows,'email_enabled',cfg.email_enabled,'email_recipient',cfg.email_recipient,
  'email_test_recipients',coalesce((select jsonb_agg(distinct t.recipient) from pintart_private.email_test_outbox t where t.kind='test' and t.status='accepted' and t.completed_at>now()-interval '7 days'),'[]'::jsonb),
  'email_events',coalesce((select jsonb_agg(jsonb_build_object('report_id',t.report_id,'status',t.status,'created_at',t.created_at) order by t.created_at desc) from (select * from pintart_private.email_test_outbox where kind='daily_summary' order by created_at desc limit 60) t),'[]'::jsonb));
 end if;
 raise exception 'Operação inválida.' using errcode='22023';
end $$;

