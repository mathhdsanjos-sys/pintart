-- Replace the blocked pg_net transport. Its publicly readable request queue must
-- never hold a Brevo key, service role key, email recipients or message bodies.
-- Cron sends only a single-use, short-lived scheduling challenge to an Edge Function.
create table pintart_private.email_transport_state(
 id integer primary key check(id=1), token_hash bytea, expires_at timestamptz, consumed_at timestamptz,
 provider_configured boolean not null default false, last_checked_at timestamptz,
 last_result text, enabled boolean not null default false,
 updated_at timestamptz not null default now(), updated_by uuid
);
insert into pintart_private.email_transport_state(id) values(1);
alter table pintart_private.email_transport_state enable row level security;
revoke all on pintart_private.email_transport_state from public,anon,authenticated,service_role;

create or replace function pintart_private.email_eligible(cid text, maintenance boolean default false) returns boolean
language sql stable security invoker set search_path='' as $$
 select exists(select 1 from pintart_core.clients c join pintart_core.record_shape r
 on r.collection='clients' and r.row_id=c.id
 where c.id=cid and c.email ~* '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' and lower(c.email) not like '%.invalid'
 and case when maintenance then r.extras->'maintenanceEmailConsent'='true'::jsonb else r.extras->'emailNotifications'='true'::jsonb end)
$$;
create function pintart_private.email_transport_tick() returns void
language plpgsql set search_path='' as $$
declare token text;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('pintart_email_transport_tick',0)) then return;end if;
 token:=encode(extensions.gen_random_bytes(32),'hex');
 update pintart_private.email_transport_state set token_hash=sha256(convert_to(token,'UTF8')),expires_at=now()+interval '5 minutes',consumed_at=null where id=1;
 -- This challenge is not a persistent secret. It can ONLY start this scheduled
 -- job once. Even interception cannot read mail or change any send parameters.
 perform net.http_post(url:='https://wjxsjhylpnxxvrtbzkij.supabase.co/functions/v1/pintart-email-dispatch',
 body:=jsonb_build_object('challenge',token),headers:='{"Content-Type":"application/json"}'::jsonb,timeout_milliseconds:=10000);
end $$;

create function pintart_private.email_transport_service(action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare configured boolean; enabled_now boolean; remaining integer; claimed jsonb; rid uuid; o pintart_private.email_outbox%rowtype; body jsonb; outcome text; status_code integer;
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
   if not configured or not enabled_now then return jsonb_build_object('authorized',true,'ids','[]'::jsonb);end if;
   if exists(select 1 from pintart_core.document_properties where section='settings' and property='emailAutomation' and value='false'::jsonb) then return jsonb_build_object('authorized',true,'ids','[]'::jsonb);end if;
   perform 1 from pintart_private.state_head where id=1 for share;
   perform pintart_private.enqueue_timed_emails();
   select greatest(0,240-count(*))::integer into remaining from pintart_private.email_outbox where attempted_at>=now()-interval '24 hours';
   with picked as (select id from pintart_private.email_outbox where status='queued' and scheduled_at<=now() order by case when kind in ('confirmation','cancellation','reschedule') then 0 else 1 end,scheduled_at,created_at limit least(remaining,10) for update skip locked),
   claimed_rows as (update pintart_private.email_outbox x set status='sending',attempted_at=now() from picked where x.id=picked.id returning x.id)
   select coalesce(jsonb_agg(id),'[]'::jsonb) into claimed from claimed_rows;
   return jsonb_build_object('authorized',true,'ids',claimed);
 end if;
 rid:=(args->>'id')::uuid;
 select * into o from pintart_private.email_outbox where id=rid and status='sending' and request_id is null for update;
 if not found then return jsonb_build_object('ok',false);end if;
 if action='payload' then
   perform 1 from pintart_private.state_head where id=1 for share;
   select enabled into enabled_now from pintart_private.email_transport_state where id=1;
   if enabled_now and not exists(select 1 from pintart_core.document_properties where section='settings' and property='emailAutomation' and value='false'::jsonb) then body:=pintart_private.email_payload(o);end if;
   if body is null then update pintart_private.email_outbox set status='skipped',completed_at=now(),reason='not_eligible_or_stale' where id=rid;return jsonb_build_object('ok',false);end if;
   return jsonb_build_object('ok',true,'payload',body);
 elsif action='finish' then
   outcome:=args->>'outcome';status_code:=(args->>'status_code')::integer;
   if outcome not in ('accepted','failed','unknown') or (outcome='accepted' and coalesce(status_code,0) not between 200 and 299) or (outcome='failed' and coalesce(status_code,0) not between 400 and 499) then raise exception 'Invalid provider result.' using errcode='22023';end if;
   update pintart_private.email_outbox set status=outcome,completed_at=now(),http_status=status_code,reason=case when outcome='accepted' then null when outcome='failed' then 'provider_rejected' else 'ambiguous_response' end where id=rid;
   return jsonb_build_object('ok',true);
 end if;
 raise exception 'Invalid worker operation.' using errcode='22023';
end $$;
revoke all on function pintart_private.email_transport_tick(),pintart_private.email_transport_service(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function pintart_private.email_transport_service(text,jsonb) to service_role;
create function public.pintart_email_transport(action text,args jsonb) returns jsonb language sql security invoker set search_path='' return pintart_private.email_transport_service(action,args);
revoke all on function public.pintart_email_transport(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.pintart_email_transport(text,jsonb) to service_role;

create function pintart_private.email_transport_config(enabled boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
declare s pintart_private.email_transport_state%rowtype;
begin
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator obrigatório.' using errcode='42501';end if;
 if enabled is null then raise exception 'Configuração inválida.' using errcode='22023';end if;
 select * into strict s from pintart_private.email_transport_state where id=1 for update;
 if enabled and (not s.provider_configured or s.last_checked_at is null or s.last_checked_at<now()-interval '30 minutes') then raise exception 'Configure a chave privada do Brevo e aguarde a verificação do worker.' using errcode='22023';end if;
 update pintart_private.email_transport_state set enabled=email_transport_config.enabled,updated_at=now(),updated_by=auth.uid() where id=1;
 return jsonb_build_object('enabled',enabled);
end $$;
revoke all on function pintart_private.email_transport_config(boolean) from public,anon,authenticated,service_role;
grant execute on function pintart_private.email_transport_config(boolean) to authenticated;
create function public.pintart_email_transport_config(enabled boolean) returns jsonb language sql security invoker set search_path='' return pintart_private.email_transport_config(enabled);
revoke all on function public.pintart_email_transport_config(boolean) from public,anon,authenticated,service_role;
grant execute on function public.pintart_email_transport_config(boolean) to authenticated;

create or replace function pintart_private.email_status_dispatch() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;s pintart_private.email_transport_state%rowtype;
begin
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Acesso administrativo obrigatório.' using errcode='42501';end if;
 select * into strict s from pintart_private.email_transport_state where id=1;
 return jsonb_build_object('enabled',s.enabled,'configured',s.provider_configured,'last_checked_at',s.last_checked_at,'transport',s.last_result,
 'attempted_today',(select count(*) from pintart_private.email_outbox where attempted_at>=now()-interval '24 hours'),'daily_cap',240,
 'counts',coalesce((select jsonb_object_agg(status,n) from (select status,count(*) n from pintart_private.email_outbox group by status) q),'{}'::jsonb),
 'events',coalesce((select jsonb_agg(j order by j->>'created_at' desc) from (select jsonb_build_object('kind',o.kind,'status',o.status,'label',coalesce(c.name,'Cadastro indisponível'),'created_at',o.created_at,'reason',o.reason) j from pintart_private.email_outbox o left join pintart_core.clients c on c.id=o.client_id order by o.created_at desc limit 30) z),'[]'::jsonb));
end $$;
-- Replace the existing job by name. Never transmit credentials through pg_net.
select cron.schedule('pintart-email-notifications','*/10 * * * *','select pintart_private.email_transport_tick();');
