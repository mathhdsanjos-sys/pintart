-- RUN ONLY IN EMPTY, ISOLATED HOMOLOGATION WITH ALL SENDERS DISABLED.
-- This tests the application projection and recovery of canonical payload.
-- It is NOT a pg_dump restore, an Auth or Storage restore, or a transport test.
begin;
do $fixture$
declare actor uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
  p jsonb; backup jsonb; res jsonb; changed jsonb; v integer; before_payload jsonb;
begin
 if exists(select 1 from pintart_core.clients)
  or exists(select 1 from pintart_core.appointments)
  or exists(select 1 from pintart_core.ledger_entries)
  or exists(select 1 from cron.job where active)
  or exists(select 1 from pintart_private.email_transport_state where enabled or provider_configured)
 then raise exception 'Fixture requires empty isolated database, with senders disabled.';end if;
 insert into auth.users(id,email,email_confirmed_at,role,aud)
 values(actor,'recovery-fixture-'||actor::text||'@example.invalid',now(),'authenticated','authenticated'),
 (outsider,'recovery-outsider-'||outsider::text||'@example.invalid',now(),'authenticated','authenticated');
 insert into pintart_private.admins(email,user_id) values('recovery-fixture-'||actor::text||'@example.invalid',actor);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider,'role','authenticated','aal','aal2')::text,true);
 begin perform public.pintart_operational_backup();raise exception 'Outsider could export data.';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal1')::text,true);
 begin perform public.pintart_operational_backup();raise exception 'AAL1 could export data.';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
 res:=public.pintart_admin_state('load','{}');
 before_payload:=res->'payload';v:=(res->>'version')::integer;
 p:=before_payload||jsonb_build_object(
  'clients','[{"id":"recovery_fixture_c","name":"Cliente fictícia","email":"recovery-fixture@example.invalid","phone":"","cashback":0,"noshow":0,"consent":false,"emailNotifications":false,"maintenanceEmailConsent":false}]'::jsonb,
  'services','[{"id":"recovery_fixture_s","name":"Procedimento fictício","price":50,"duration":60,"active":true}]'::jsonb,
  'appointments','[{"id":"recovery_fixture_a","client":"recovery_fixture_c","service":"recovery_fixture_s","date":"2098-01-01","time":"09:00","duration":60,"price":50,"status":"Confirmado","extras":0}]'::jsonb
 );
 res:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',p,'remove','[]'::jsonb));
 v:=(res->>'version')::integer;
 backup:=public.pintart_operational_backup();
 if backup->>'scope'<>'operational' or backup->'payload' is distinct from res->'payload'
   or (backup->>'version')::integer<>v or backup#>>'{payload,clients,0,id}'<>'recovery_fixture_c'
   or backup#>>'{payload,appointments,0,id}'<>'recovery_fixture_a'
   or not pintart_core.snapshot_integrity()
 then raise exception 'Synthetic operational backup not consistent.';end if;
 changed:=jsonb_set(backup->'payload','{clients,0,name}','"Nome fictício alterado"');
 res:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',jsonb_build_object('clients',changed->'clients'),'remove','[]'::jsonb));
 v:=(res->>'version')::integer;
 if res#>>'{payload,clients,0,name}'<>'Nome fictício alterado' then raise exception 'Synthetic change not applied.';end if;
 res:=public.pintart_admin_state('save',jsonb_build_object('version',v,'patch',backup->'payload','remove','[]'::jsonb));
 if res->'payload' is distinct from backup->'payload' or not pintart_core.snapshot_integrity() then raise exception 'Synthetic payload recovery is not equivalent.';end if;
 if not exists(select 1 from pintart_core.clients where id='recovery_fixture_c' and name='Cliente fictícia')
   or not exists(select 1 from pintart_core.appointments where id='recovery_fixture_a' and client_id='recovery_fixture_c')
 then raise exception 'Relational recovery missing records.';end if;
end $fixture$;
rollback;
select 'synthetic_application_payload_recovery_pass' as result;
