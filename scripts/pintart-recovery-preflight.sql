-- Read-only inventory for both origin and an isolated destination. No secrets,
-- job command text, file paths, user identities, or customer records output.
begin read only;
select n.nspname as schema,count(*) filter(where c.relkind='r') as tables,
 count(*) filter(where c.relkind='r' and c.relrowsecurity) as tables_with_rls,
 count(*) filter(where c.relkind='v') as views
 from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname in ('public','pintart_private','pintart_core')
 group by n.nspname order by n.nspname;
select schemaname,count(*) as policy_count from pg_policies
 where schemaname in ('public','pintart_private','pintart_core','storage','auth')
 group by schemaname order by schemaname;
select n.nspname as schema,count(*) as functions,count(*) filter(where p.prosecdef) as security_definer
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname in ('public','pintart_private','pintart_core')
 group by n.nspname order by n.nspname;
select count(*) as auth_accounts from auth.users;
select count(*) as storage_buckets from storage.buckets;
select count(*) as private_storage_objects from storage.objects o join storage.buckets b on b.id=o.bucket_id where not b.public;
select count(*) as scheduled_jobs,count(*) filter(where active) as active from cron.job;
rollback;
