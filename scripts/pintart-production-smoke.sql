-- Non-mutating smoke test for the production and isolated database.
-- No customer identifiers, private settings, secrets or message text returned.
begin read only;
do $checks$
begin
 if not pintart_core.snapshot_integrity() then raise exception 'Relational snapshot inconsistent'; end if;
 if exists (select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname in ('pintart_core','pintart_private') and c.relkind in ('r','p') and not c.relrowsecurity) then
   raise exception 'Business table RLS disabled';
 end if;
 if exists (select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname in ('pintart_core','pintart_private') and c.relkind in ('r','p','v','m')
   and (has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE') or has_table_privilege('authenticated',c.oid,'SELECT,INSERT,UPDATE,DELETE'))) then
   raise exception 'Direct business data access exposed';
 end if;
end $checks$;
select jsonb_build_object(
 'integrity',pintart_core.snapshot_integrity(),
 'clients',(select count(*) from pintart_core.clients),
 'appointments',(select count(*) from pintart_core.appointments),
 'financial_entries',(select count(*) from pintart_core.ledger_entries),
 'active_jobs',(select count(*) from cron.job where active),
 'latest_job_failures',(select count(*) from cron.job j join lateral (select status from cron.job_run_details r where r.jobid=j.jobid order by r.runid desc limit 1) r on true where j.active and r.status='failed'),
 'verified_factors',(select count(*) from auth.mfa_factors where status='verified'),
 'transport_enabled',(select enabled from pintart_private.email_transport_state where id=1),
 'provider_configured',(select provider_configured from pintart_private.email_transport_state where id=1),
 'daily_email_enabled',(select email_enabled from pintart_private.relationship_daily_config where id=1),
 'attachments_accepted',(select count(*) from pintart_private.email_test_outbox where attachment_test and status='accepted')
) as health;
set local role anon;
do $authorization$
begin
 perform set_config('request.jwt.claims','{"role":"anon"}',true);
 perform set_config('request.jwt.claim.sub','',true);
 begin
   perform public.pintart_admin_state('load','{}');
   raise exception 'Unauthenticated administrative read accepted';
 exception when insufficient_privilege then null; end;
 begin
   perform public.pintart_operational_backup();
   raise exception 'Unauthenticated backup accepted';
 exception when insufficient_privilege then null; end;
end $authorization$;
reset role;
rollback;
select 'read_only_production_smoke_pass' as result;
