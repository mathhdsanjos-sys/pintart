-- Automatic transactional email, isolated from public API and WhatsApp consent.
-- No existing appointment is backfilled. Explicit per-client channel consent is required.
create extension if not exists pg_net with schema extensions;

create table pintart_private.email_outbox(
 id uuid primary key default gen_random_uuid(),
 event_key text not null unique,
 kind text not null check(kind in ('confirmation','cancellation','reschedule','reminder_24h','reminder_2h','maintenance_7d','maintenance_due','maintenance_3d')),
 client_id text not null,
 recipient_hash text not null,
 appointment_id text,
 slot timestamp without time zone,
 old_slot timestamp without time zone,
 expected_status text,
 maintenance_due date,
 scheduled_at timestamptz not null default now(),
 expires_at timestamptz not null,
 status text not null default 'queued' check(status in ('queued','sending','accepted','failed','unknown','skipped')),
 request_id bigint unique,
 attempted_at timestamptz,
 completed_at timestamptz,
 http_status integer,
 reason text,
 created_at timestamptz not null default now()
);
alter table pintart_private.email_outbox enable row level security;
revoke all on table pintart_private.email_outbox from public,anon,authenticated;
create index email_outbox_queued_idx on pintart_private.email_outbox(scheduled_at,created_at) where status='queued';
create index email_outbox_attempted_idx on pintart_private.email_outbox(attempted_at) where attempted_at is not null;
create index email_outbox_appointment_idx on pintart_private.email_outbox(appointment_id) where status='queued';
create index if not exists email_outbox_recent_idx on pintart_private.email_outbox(created_at desc);

-- An explicit opt-in for each category. Missing or legacy checkbox = false.
create function pintart_private.email_eligible(cid text, maintenance boolean default false) returns boolean
language sql stable security invoker set search_path='' as $$
 select exists(select 1 from pintart_core.clients c join pintart_core.record_shape r
   on r.collection='clients' and r.row_id=c.id
   where c.id=cid and c.email ~* '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
   and case when maintenance then r.extras->'maintenanceEmailConsent'='true'::jsonb
            else r.extras->'emailNotifications'='true'::jsonb end)
$$;

-- Lock and state checks are enforced again when the worker sends; queued old notices get superseded.
create function pintart_private.queue_appointment_email() returns trigger
language plpgsql security invoker set search_path='' as $$
declare k text; newslot timestamp; oldslot timestamp; instant timestamptz; recipient text;
begin
 if tg_op='DELETE' then
   update pintart_private.email_outbox set status='skipped',completed_at=now(),reason='appointment_removed'
     where appointment_id=old.id and status='queued';
   return old;
 end if;
 newslot:=new.appointment_date+new.start_time;
 instant:=newslot at time zone 'America/Sao_Paulo';
 if tg_op='UPDATE' then
   oldslot:=old.appointment_date+old.start_time;
   if (old.status,oldslot,old.client_id,old.service_id) is not distinct from (new.status,newslot,new.client_id,new.service_id) then return new; end if;
   update pintart_private.email_outbox set status='skipped',completed_at=now(),reason='appointment_changed'
     where appointment_id=new.id and status='queued';
   if old.client_id is distinct from new.client_id then return new; end if;
   if new.status='Cancelado' and old.status in ('Pendente','Confirmado') and instant>now() then k:='cancellation';
   elsif new.status in ('Pendente','Confirmado') and old.status in ('Pendente','Confirmado') and oldslot is distinct from newslot and instant>now() then k:='reschedule';
   elsif new.status='Confirmado' and old.status is distinct from 'Confirmado' and instant>now() then k:='confirmation'; end if;
 elsif new.status='Confirmado' and instant>now() then k:='confirmation';
 end if;
 if k is not null then
   select encode(sha256(convert_to(c.email,'UTF8')),'hex') into recipient from pintart_core.clients c where c.id=new.client_id;
   if recipient is null then return new; end if;
   insert into pintart_private.email_outbox(event_key,kind,client_id,recipient_hash,appointment_id,slot,old_slot,expected_status,expires_at)
   values(k||':'||new.id||':'||gen_random_uuid(),k,new.client_id,recipient,new.id,newslot,oldslot,new.status,
     case when k='cancellation' then now()+interval '24 hours' else least(instant,now()+interval '24 hours') end);
 end if;
 return new;
end $$;
create trigger queue_appointment_email_trigger after insert or update or delete on pintart_core.appointments for each row execute function pintart_private.queue_appointment_email();

create function pintart_private.maintenance_due_date(cid text) returns date
language sql stable security invoker set search_path='' as $$
 select coalesce(
   (select a.appointment_date+s.maintenance_days from pintart_core.appointments a join pintart_core.services s on s.id=a.service_id
    where a.client_id=cid and a.status='Concluído' and not s.secondary and s.maintenance_days>0
    order by a.appointment_date desc,a.start_time desc,a.id desc limit 1),
   (select c.last_visit+21 from pintart_core.clients c where c.id=cid))
$$;
create function pintart_private.email_no_future_booking(cid text) returns boolean
language sql stable security invoker set search_path='' as $$
 select not exists(select 1 from pintart_core.appointments a where a.client_id=cid
   and a.status in ('Pendente','Confirmado') and ((a.appointment_date+a.start_time) at time zone 'America/Sao_Paulo')>now())
$$;

-- Rolling windows mean suspended jobs do not send outdated reminders on resumption.
create function pintart_private.enqueue_timed_emails() returns integer
language plpgsql security invoker set search_path='' as $$
declare n integer; m integer; local_today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 insert into pintart_private.email_outbox(event_key,kind,client_id,recipient_hash,appointment_id,slot,expected_status,scheduled_at,expires_at)
 select w.kind||':'||a.id||':'||to_char(a.appointment_date+a.start_time,'YYYY-MM-DD HH24:MI'),w.kind,a.client_id,encode(sha256(convert_to(c.email,'UTF8')),'hex'),a.id,
   a.appointment_date+a.start_time,'Confirmado',now(),((a.appointment_date+a.start_time) at time zone 'America/Sao_Paulo')-w.min_before
 from pintart_core.appointments a join pintart_core.clients c on c.id=a.client_id
 cross join (values('reminder_24h',interval '24 hours',interval '22 hours'),('reminder_2h',interval '2 hours',interval '30 minutes')) w(kind,max_before,min_before)
 where a.status='Confirmado' and a.appointment_date between local_today and local_today+2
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
 where (now() at time zone 'America/Sao_Paulo')::time>=time '09:00'
 and d.due=local_today+w.offset_days and pintart_private.email_eligible(c.id,true)
 and pintart_private.email_no_future_booking(c.id)
 on conflict(event_key) do nothing;
 get diagnostics m=row_count;
 return n+m;
end $$;

-- Build only the message currently eligible; no secret, email token, financial value,
-- personal notes or sensitive history appears in an outbound notification.
create function pintart_private.email_payload(o pintart_private.email_outbox) returns jsonb
language plpgsql stable security invoker set search_path='' as $$
declare c pintart_core.clients%rowtype; a pintart_core.appointments%rowtype; svc text;
  subject text; line text; detail text; plain text; html text; is_maintenance boolean:=o.kind like 'maintenance_%';
begin
 if o.expires_at<=now() or not pintart_private.email_eligible(o.client_id,is_maintenance) then return null; end if;
 select * into c from pintart_core.clients where id=o.client_id;
 if not found or encode(sha256(convert_to(c.email,'UTF8')),'hex') is distinct from o.recipient_hash then return null; end if;
 if is_maintenance then
   if o.maintenance_due is distinct from pintart_private.maintenance_due_date(o.client_id)
      or not pintart_private.email_no_future_booking(o.client_id) then return null; end if;
   subject:='Hora de cuidar das suas unhas | Pintart';
   line:='O período recomendado para sua manutenção está próximo.';
   detail:='Previsão de manutenção: '||to_char(o.maintenance_due,'DD/MM/YYYY')||'. Entre em contato com o estúdio para reservar um horário.';
 else
   select * into a from pintart_core.appointments where id=o.appointment_id and client_id=o.client_id;
   if not found or (a.appointment_date+a.start_time) is distinct from o.slot
      or a.status is distinct from o.expected_status then return null; end if;
   if o.kind<>'cancellation' and (o.slot at time zone 'America/Sao_Paulo')<=now() then return null; end if;
   select s.name into svc from pintart_core.services s where s.id=a.service_id;
   if svc is null then return null; end if;
   detail:='Horário: '||to_char(o.slot,'DD/MM/YYYY "às" HH24:MI')||' (horário de Brasília).';
   case o.kind
     when 'confirmation' then subject:='Agendamento confirmado | Pintart'; line:='Seu atendimento foi confirmado!';
     when 'cancellation' then subject:='Agendamento cancelado | Pintart'; line:='Seu atendimento foi cancelado.';
     when 'reschedule' then subject:='Agendamento reagendado | Pintart'; line:='Seu horário foi atualizado.'; detail:='Horário anterior: '||to_char(o.old_slot,'DD/MM/YYYY "às" HH24:MI')||'. Novo '||lower(detail)||case when a.status='Pendente' then ' A reserva continua pendente de confirmação.' else '' end;
     else subject:='Lembrete de atendimento | Pintart'; line:='Seu atendimento está chegando!';
   end case;
   -- Keep the email succinct: avoid exposing procedure, balances or notes.
 end if;
 plain:='Olá! '||line||E'\n\n'||detail||E'\n\nSe precisar de ajuda, responda a este e-mail.\nPintart Esmalteria';
 html:='<html lang="pt-BR"><body style="margin:0;background:#f7f3ef;color:#182539;font-family:Arial,sans-serif"><div style="padding:32px 12px"><div style="max-width:560px;margin:auto;background:#fffaf6;border:1px solid #e9ddd4;border-radius:12px;padding:32px"><p style="font-family:Georgia,serif;font-size:28px;font-weight:bold;color:#182539;margin:0 0 20px">Pintart</p><h1 style="font-family:Georgia,serif;font-size:23px;margin:0 0 14px">'
 ||line||'</h1><p style="font-size:15px;line-height:1.6">'||detail||'</p><p style="font-size:14px;line-height:1.6">Se precisar de ajuda, responda a este e-mail.</p><p style="color:#74675d;font-size:12px">Pintart Esmalteria</p></div></div></body></html>';
 return jsonb_build_object('sender',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
   'replyTo',jsonb_build_object('name','Pintart Esmalteria','email','pintartesmalteriaa@gmail.com'),
   'to',jsonb_build_array(jsonb_build_object('email',c.email)),
   'subject',subject,'textContent',plain,'htmlContent',html,'tags',jsonb_build_array('pintart-notificacao',o.kind),
   'headers',jsonb_build_object('idempotencyKey',o.id::text));
end $$;

create function pintart_private.reconcile_email_responses() returns integer
language plpgsql security invoker set search_path='' as $$
declare n integer;
begin
 update pintart_private.email_outbox o set
  status=case when r.status_code between 200 and 299 then 'accepted' when r.status_code between 400 and 499 then 'failed' else 'unknown' end,
  http_status=r.status_code,completed_at=now(),
  reason=case when r.status_code between 200 and 299 then null when r.status_code between 400 and 499 then 'provider_rejected' else 'ambiguous_response' end
 from net._http_response r where o.request_id=r.id and o.status='sending';
 get diagnostics n=row_count;
 update pintart_private.email_outbox set status='unknown',completed_at=now(),reason='response_missing'
 where status='sending' and attempted_at<now()-interval '15 minutes';
 return n;
end $$;

create function pintart_private.email_worker() returns integer
language plpgsql security invoker set search_path='' as $$
declare o pintart_private.email_outbox%rowtype; payload jsonb; key text; remaining integer; n integer:=0; rid bigint;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('pintart_email_worker',0)) then return 0; end if;
 perform pintart_private.reconcile_email_responses();
 update pintart_private.email_outbox set status='skipped',completed_at=now(),reason='expired'
 where status='queued' and expires_at<=now();
 -- Missing consent and missing secret are safe defaults. A pause stops all new API requests.
 if exists(select 1 from pintart_core.document_properties where section='settings' and property='emailAutomation' and value='false'::jsonb)
 then return 0; end if;
 select decrypted_secret into key from vault.decrypted_secrets where name='pintart_brevo_transactional_api' limit 1;
 if key is null or length(key)<20 then return 0; end if;
 perform pintart_private.enqueue_timed_emails();
 -- Reserve part of the Brevo Free allowance for Auth and other manual mail.
 select greatest(0,240-count(*))::integer into remaining from pintart_private.email_outbox
 where attempted_at >= now()-interval '24 hours';
 for o in select * from pintart_private.email_outbox where status='queued' and scheduled_at<=now()
   order by case when kind in ('confirmation','cancellation','reschedule') then 0 else 1 end,scheduled_at,created_at
   limit least(remaining,15) for update skip locked loop
   payload:=pintart_private.email_payload(o);
   if payload is null then
     update pintart_private.email_outbox set status='skipped',completed_at=now(),reason='not_eligible_or_stale' where id=o.id;
     continue;
   end if;
   -- net security is restricted below; the token is never stored in the outbox or code.
   select net.http_post(url:='https://api.brevo.com/v3/smtp/email',
     body:=payload,headers:=jsonb_build_object('Content-Type','application/json','Accept','application/json','api-key',key),
     timeout_milliseconds:=10000) into rid;
   update pintart_private.email_outbox set status='sending',attempted_at=now(),request_id=rid where id=o.id;
   n:=n+1;
 end loop;
 return n;
end $$;

-- All workers are private. The endpoint exposes only status to verified staff, never email bodies or secrets.
create function pintart_private.email_status_dispatch() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if (select auth.uid()) is null or not (select pintart_private.is_admin()) then
   raise exception 'Acesso administrativo obrigatório.' using errcode='42501'; end if;
 select jsonb_build_object(
  'enabled',not exists(select 1 from pintart_core.document_properties where section='settings' and property='emailAutomation' and value='false'::jsonb),
  'configured',exists(select 1 from vault.secrets where name='pintart_brevo_transactional_api'),
  'attempted_today',(select count(*) from pintart_private.email_outbox where attempted_at>=now()-interval '24 hours'),
  'daily_cap',240,
  'counts',coalesce((select jsonb_object_agg(status,n) from (select status,count(*) n from pintart_private.email_outbox group by status) q),'{}'::jsonb),
  'events',coalesce((select jsonb_agg(j order by j->>'created_at' desc) from
     (select jsonb_build_object('kind',o.kind,'status',o.status,'label',coalesce(c.name,'Cadastro indisponível'),'created_at',o.created_at,'slot',o.slot,'maintenance_due',o.maintenance_due,'reason',o.reason) j
      from pintart_private.email_outbox o left join pintart_core.clients c on c.id=o.client_id order by o.created_at desc limit 30) z),'[]'::jsonb)) into result;
 return result;
end $$;
revoke all on function pintart_private.email_eligible(text,boolean),pintart_private.queue_appointment_email(),pintart_private.maintenance_due_date(text),pintart_private.email_no_future_booking(text),pintart_private.enqueue_timed_emails(),pintart_private.email_payload(pintart_private.email_outbox),pintart_private.reconcile_email_responses(),pintart_private.email_worker(),pintart_private.email_status_dispatch() from public,anon,authenticated;
grant execute on function pintart_private.email_status_dispatch() to authenticated;
create function public.pintart_email_status() returns jsonb
language sql stable security invoker set search_path='' as $$ select pintart_private.email_status_dispatch() $$;
revoke all on function public.pintart_email_status() from public,anon,authenticated;
grant execute on function public.pintart_email_status() to authenticated;

-- Do not allow browser roles to read pg_net's queued headers or response content.
revoke all on schema net from public,anon,authenticated;
revoke all on all tables in schema net from public,anon,authenticated;
revoke execute on all functions in schema net from public,anon,authenticated;
-- Existing review and waitlist jobs are unchanged. This small job runs every 10 minutes.
select cron.schedule('pintart-email-notifications','*/10 * * * *','select pintart_private.email_worker();');

-- Rollback-only tests, with invalid test-domain email and no HTTP requests.
do $test$
declare d timestamp:=(now() at time zone 'America/Sao_Paulo')+interval '23 hours 30 minutes';
  t date:=(now() at time zone 'America/Sao_Paulo')::date;
  oid uuid; payload jsonb; cnt integer; ord integer;
begin
 begin
   insert into pintart_core.clients(id,name,email,last_visit,cashback,no_show_count,consent)
   values('email_fixture_client','Fixture','email-fixture@example.invalid',t-14,0,0,false);
   select coalesce(max(ordinal),0)+1 into ord from pintart_core.record_shape where collection='clients';
   insert into pintart_core.record_shape(collection,row_id,ordinal,extras,representation,absent)
   values('clients','email_fixture_client',ord,'{"emailNotifications":true,"maintenanceEmailConsent":true}'::jsonb,'{}',array[]::text[]);
   insert into pintart_core.services(id,name,category,base_price,duration_minutes,maintenance_days,maximum_days,active,secondary)
   values('email_fixture_service','Fixture','Teste',50,20,21,30,true,false);
   insert into pintart_core.appointments(id,client_id,service_id,appointment_date,start_time,duration_minutes,price,status,repair_count)
   values('email_fixture_appt','email_fixture_client','email_fixture_service',d::date,d::time,20,50,'Pendente',0);
   if exists(select 1 from pintart_private.email_outbox where appointment_id='email_fixture_appt') then
      raise exception 'Pending appointment generated confirmation';end if;
   update pintart_core.appointments set status='Confirmado' where id='email_fixture_appt';
   select id into strict oid from pintart_private.email_outbox where appointment_id='email_fixture_appt' and kind='confirmation';
   select pintart_private.email_payload(o) into payload from pintart_private.email_outbox o where id=oid;
   if payload->>'subject' is distinct from 'Agendamento confirmado | Pintart' then raise exception 'Confirmation payload missing';end if;
   update pintart_core.appointments set price=51 where id='email_fixture_appt';
   if (select count(*) from pintart_private.email_outbox where appointment_id='email_fixture_appt' and kind='confirmation')<>1 then raise exception 'Duplicate confirmation';end if;
   perform pintart_private.enqueue_timed_emails(); perform pintart_private.enqueue_timed_emails();
   if (select count(*) from pintart_private.email_outbox where appointment_id='email_fixture_appt' and kind='reminder_24h')<>1 then raise exception 'Reminder missing or duplicated';end if;
   update pintart_core.appointments set appointment_date=appointment_date+1 where id='email_fixture_appt';
   if not exists(select 1 from pintart_private.email_outbox where appointment_id='email_fixture_appt' and kind='reschedule' and status='queued')
      or (select status from pintart_private.email_outbox where id=oid)<>'skipped' then raise exception 'Reschedule did not supersede stale reminder';end if;
   update pintart_core.appointments set status='Cancelado' where id='email_fixture_appt';
   select pintart_private.email_payload(o) into payload from pintart_private.email_outbox o where appointment_id='email_fixture_appt' and kind='cancellation';
   if payload->>'subject' is distinct from 'Agendamento cancelado | Pintart' then raise exception 'Cancellation payload missing';end if;
   update pintart_core.record_shape set extras='{"emailNotifications":false,"maintenanceEmailConsent":false}' where collection='clients' and row_id='email_fixture_client';
   select pintart_private.email_payload(o) into payload from pintart_private.email_outbox o where appointment_id='email_fixture_appt' and kind='cancellation';
   if payload is not null then raise exception 'No opt-in but payload built';end if;
   if pintart_private.maintenance_due_date('email_fixture_client')<>t+7 then raise exception 'Maintenance due date mismatch';end if;
   update pintart_core.record_shape set extras='{"emailNotifications":true,"maintenanceEmailConsent":true}' where collection='clients' and row_id='email_fixture_client';
   perform pintart_private.enqueue_timed_emails();perform pintart_private.enqueue_timed_emails();
   if (now() at time zone 'America/Sao_Paulo')::time>=time '09:00' then
     if (select count(*) from pintart_private.email_outbox where client_id='email_fixture_client' and kind='maintenance_7d')<>1 then raise exception 'Maintenance not deduplicated';end if;
   end if;
   -- The fixture must never commit or invoke the worker.
   raise exception using errcode='P7777',message='rollback email fixtures';
 exception when sqlstate 'P7777' then null;
 end;
 if exists(select 1 from pintart_private.email_outbox where client_id='email_fixture_client') or exists(select 1 from pintart_core.clients where id='email_fixture_client') then
   raise exception 'Email fixture rollback failed';end if;
end $test$;
