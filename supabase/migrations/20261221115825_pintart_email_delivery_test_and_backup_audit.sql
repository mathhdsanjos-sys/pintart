create table pintart_private.email_test_outbox(
 id uuid primary key default gen_random_uuid(),recipient text not null, requested_by uuid not null,
 status text not null default 'queued' check(status in ('queued','sending','accepted','failed','unknown','skipped')),
 created_at timestamptz not null default now(),expires_at timestamptz not null default now()+interval '30 minutes',
 attempted_at timestamptz,completed_at timestamptz,http_status integer
);
alter table pintart_private.email_test_outbox enable row level security;
revoke all on pintart_private.email_test_outbox from public,anon,authenticated,service_role;
create function pintart_private.email_test_request(recipient text, confirmed boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
declare target text:=lower(trim(recipient));rid uuid;
begin
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator obrigatório.' using errcode='42501';end if;
 if confirmed is distinct from true or target is null or length(target) not between 5 and 254 or target !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' or target like '%.invalid' then raise exception 'Confirme um e-mail de teste que você controla.' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('pintart_email_test',0));
 if not exists(select 1 from pintart_private.email_transport_state where id=1 and provider_configured and last_checked_at>now()-interval '30 minutes') then raise exception 'Chave do Brevo ainda não confirmada pelo serviço.' using errcode='22023';end if;
 if (select count(*) from pintart_private.email_test_outbox where created_at>=now()-interval '24 hours')>=3 then raise exception 'Limite de três testes em 24 horas.' using errcode='22023';end if;
 if exists(select 1 from pintart_private.email_test_outbox where status in ('queued','sending') and expires_at>now()) then raise exception 'Aguarde o teste anterior.' using errcode='22023';end if;
 insert into pintart_private.email_test_outbox(recipient,requested_by) values(target,auth.uid()) returning id into rid;
 return jsonb_build_object('id',rid,'status','queued');
end $$;
revoke all on function pintart_private.email_test_request(text,boolean) from public,anon,authenticated,service_role;
grant execute on function pintart_private.email_test_request(text,boolean) to authenticated;
create function public.pintart_email_test_request(recipient text,confirmed boolean) returns jsonb language sql security invoker set search_path='' return pintart_private.email_test_request(recipient,confirmed);
revoke all on function public.pintart_email_test_request(text,boolean) from public,anon,authenticated,service_role;
grant execute on function public.pintart_email_test_request(text,boolean) to authenticated;

create or replace function pintart_private.email_transport_service(action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare configured boolean; enabled_now boolean; remaining integer; claimed jsonb; rid uuid; o pintart_private.email_outbox%rowtype; body jsonb; outcome text; status_code integer; testrow pintart_private.email_test_outbox%rowtype; test_ids jsonb;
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
   with picked as (select id from pintart_private.email_test_outbox where status='queued' order by created_at limit least(remaining,3) for update skip locked),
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

create or replace function pintart_private.enqueue_timed_emails() returns integer
language plpgsql security invoker set search_path='' as $$
declare n integer; m integer; local_today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 insert into pintart_private.email_outbox(event_key,kind,client_id,recipient_hash,appointment_id,slot,expected_status,scheduled_at,expires_at)
 select w.kind||':'||a.id||':'||to_char(a.appointment_date+a.start_time,'YYYY-MM-DD HH24:MI'),w.kind,a.client_id,encode(sha256(convert_to(c.email,'UTF8')),'hex'),a.id,
   a.appointment_date+a.start_time,'Confirmado',now(),((a.appointment_date+a.start_time) at time zone 'America/Sao_Paulo')-w.min_before
 from pintart_core.appointments a join pintart_core.clients c on c.id=a.client_id
 cross join (values('reminder_24h',interval '24 hours',interval '22 hours'),('reminder_2h',interval '2 hours',interval '30 minutes')) w(kind,max_before,min_before)
 where pintart_private.relationship_rule('r1') and a.status='Confirmado' and a.appointment_date between local_today and local_today+2
   and ((a.appointment_date+a.start_time) at time zone 'America/Sao_Paulo')>now()+w.min_before
   and ((a.appointment_date+a.start_time) at time zone 'America/Sao_Paulo')<=now()+w.max_before
   and pintart_private.email_eligible(a.client_id,false)
 on conflict(event_key) do nothing;
 get diagnostics n=row_count;
 -- One message on each configured maintenance milestone, no future appointment.
 insert into pintart_private.email_outbox(event_key,kind,client_id,recipient_hash,maintenance_due,scheduled_at,expires_at)
 select w.kind||':'||c.id||':'||d.due::text,w.kind,c.id,encode(sha256(convert_to(c.email,'UTF8')),'hex'),d.due,now(),(local_today+1)::timestamp at time zone 'America/Sao_Paulo'
 from pintart_core.clients c cross join lateral (select pintart_private.maintenance_due_date(c.id) due) d
 cross join (values('maintenance_7d',7),('maintenance_due',0),('maintenance_3d',-3)) w(kind,offset_days)
 where pintart_private.relationship_rule('r2') and (now() at time zone 'America/Sao_Paulo')::time>=time '09:00'
 and d.due=local_today+w.offset_days and pintart_private.email_eligible(c.id,true)
 and pintart_private.email_no_future_booking(c.id)
 on conflict(event_key) do nothing;
 get diagnostics m=row_count;
 return n+m;
end $$;


create or replace function pintart_private.email_transport_config(enabled boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
declare s pintart_private.email_transport_state%rowtype;
begin
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator obrigatório.' using errcode='42501';end if;
 if enabled is null then raise exception 'Configuração inválida.' using errcode='22023';end if;
 select * into strict s from pintart_private.email_transport_state where id=1 for update;
 if enabled and (not s.provider_configured or s.last_checked_at is null or s.last_checked_at<now()-interval '30 minutes') then raise exception 'Configure a chave privada do Brevo e aguarde a verificação do worker.' using errcode='22023';end if;
 if enabled and not exists(select 1 from pintart_private.email_test_outbox where status='accepted' and completed_at>now()-interval '7 days') then raise exception 'Primeiro envie um e-mail de teste e confira o recebimento.' using errcode='22023';end if;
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
 'attempted_today',(select count(*) from pintart_private.email_outbox where attempted_at>=now()-interval '24 hours')+(select count(*) from pintart_private.email_test_outbox where attempted_at>=now()-interval '24 hours'), 'test_accepted_recently',exists(select 1 from pintart_private.email_test_outbox where status='accepted' and completed_at>now()-interval '7 days'), 'tests',coalesce((select jsonb_agg(to_jsonb(t) - 'requested_by' order by t.created_at desc) from (select * from pintart_private.email_test_outbox order by created_at desc limit 10) t),'[]'::jsonb),'daily_cap',240,
 'counts',coalesce((select jsonb_object_agg(status,n) from (select status,count(*) n from pintart_private.email_outbox group by status) q),'{}'::jsonb),
 'events',coalesce((select jsonb_agg(j order by j->>'created_at' desc) from (select jsonb_build_object('kind',o.kind,'status',o.status,'label',coalesce(c.name,'Cadastro indisponível'),'created_at',o.created_at,'reason',o.reason) j from pintart_private.email_outbox o left join pintart_core.clients c on c.id=o.client_id order by o.created_at desc limit 30) z),'[]'::jsonb));
end $$;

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
  'finance_export_events',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.finance_export_events t),'[]'::jsonb),
  'relationship_notices',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.relationship_notices t),'[]'::jsonb),
  'relationship_daily_reports',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.relationship_daily_reports t),'[]'::jsonb),
  'relationship_daily_config',(select jsonb_agg(to_jsonb(t)||jsonb_build_object('id',t.id::text)) from pintart_private.relationship_daily_config t),
  'email_outbox',coalesce((select jsonb_agg(to_jsonb(t)-'recipient_hash'-'request_id' order by t.id) from pintart_private.email_outbox t),'[]'::jsonb),
  'email_test_outbox',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.email_test_outbox t),'[]'::jsonb)
 );
 -- Preserve compatibility for the currently deployed v4 UI while no v5
 -- records exist. Once new records exist, never silently omit them.
 if jsonb_array_length(records->'email_outbox')>0 or jsonb_array_length(records->'email_test_outbox')>0 or jsonb_array_length(records->'relationship_notices')>0 or jsonb_array_length(records->'relationship_daily_reports')>0 or exists(select 1 from pintart_private.relationship_daily_config where updated_by is not null) then
 backup_version:=10;
 else
 records:=records-'relationship_notices'-'relationship_daily_reports'-'relationship_daily_config'-'email_outbox'-'email_test_outbox';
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
 end if;
 result:=jsonb_build_object('source','cloud','scope','operational','schemaVersion',backup_version,'version',h.version,
  'capturedAt',statement_timestamp(),'payload',p,'records',records,
  'counts',(select jsonb_object_agg(k,jsonb_array_length(v)) from jsonb_each(records) e(k,v)));
 -- Keep an explicit size ceiling well below client-side encrypted-file limit.
 if octet_length(result::text)>60000000 then
   raise exception 'Cópia operacional muito grande. Solicite exportação administrativa do banco.' using errcode='54000';end if;
 return result;
end $function$;
