-- Read-only structural inventory. Run on origin and isolated destination.
-- No table contents, SQL bodies, policy expressions, job commands, keys or identities.
-- The result is NOT a backup and does NOT prove data/content equivalence.
with app_rel as (
 select c.oid,n.nspname as schema_name,c.relname as name,c.relkind,
        c.relrowsecurity as rls,c.relforcerowsecurity as force_rls
 from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname in ('public','pintart_private','pintart_core')
 and c.relkind in ('r','p','v','m','S')
), structure as (
 select 'relations' as group_name,jsonb_build_array(schema_name,name,relkind::text,rls,force_rls) as item from app_rel
 union all
 select 'columns',jsonb_build_array(r.schema_name,r.name,a.attnum,a.attname,format_type(a.atttypid,a.atttypmod),a.attnotnull,a.attidentity::text,a.attgenerated::text,a.atthasdef)
 from app_rel r join pg_attribute a on a.attrelid=r.oid where a.attnum>0 and not a.attisdropped
 union all
 select 'constraints',jsonb_build_array(r.schema_name,r.name,c.conname,c.contype::text,c.convalidated,c.condeferrable,c.condeferred,c.conkey,
    rn.nspname,ref.relname,c.confkey,c.confupdtype::text,c.confdeltype::text)
 from app_rel r join pg_constraint c on c.conrelid=r.oid
 left join pg_class ref on ref.oid=c.confrelid left join pg_namespace rn on rn.oid=ref.relnamespace
 union all
 select 'indexes',jsonb_build_array(r.schema_name,r.name,ic.relname,i.indisunique,i.indisprimary,i.indisvalid,i.indkey::text,i.indnkeyatts,i.indnatts,am.amname,i.indpred is not null,i.indexprs is not null)
 from app_rel r join pg_index i on i.indrelid=r.oid join pg_class ic on ic.oid=i.indexrelid join pg_am am on am.oid=ic.relam
 union all
 select 'triggers',jsonb_build_array(r.schema_name,r.name,t.tgname,t.tgenabled::text,t.tgtype,n.nspname,p.proname,t.tgqual is not null)
 from app_rel r join pg_trigger t on t.tgrelid=r.oid join pg_proc p on p.oid=t.tgfoid join pg_namespace n on n.oid=p.pronamespace
 where not t.tgisinternal
 union all
 select 'functions',jsonb_build_array(n.nspname,p.proname,oidvectortypes(p.proargtypes),format_type(p.prorettype,null),p.prosecdef,p.provolatile::text,p.prokind::text,
    has_function_privilege('anon',p.oid,'EXECUTE'),has_function_privilege('authenticated',p.oid,'EXECUTE'))
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname in ('public','pintart_private','pintart_core')
 union all
 select 'policies',jsonb_build_array(schemaname,tablename,policyname,permissive,cmd,roles,qual is not null,with_check is not null)
 from pg_policies where schemaname in ('public','pintart_private','pintart_core','auth','storage')
 union all
 select 'grants',jsonb_build_array(r.schema_name,r.name,role_name,permission,has_table_privilege(role_name,r.oid,permission))
 from app_rel r cross join (values ('anon'),('authenticated'),('service_role')) roles(role_name)
 cross join (values ('SELECT'),('INSERT'),('UPDATE'),('DELETE'),('TRUNCATE'),('REFERENCES'),('TRIGGER')) perms(permission)
 where r.relkind in ('r','p','v','m')
 union all
 select 'extensions',jsonb_build_array(extname,extversion) from pg_extension
), group_names(group_name) as (
 values ('relations'),('columns'),('constraints'),('indexes'),('triggers'),('functions'),('policies'),('grants'),('extensions')
), fingerprints as (
 select g.group_name,count(s.item) as item_count,
 encode(sha256(convert_to(coalesce(jsonb_agg(s.item order by s.item::text collate "C") filter(where s.item is not null),'[]')::text,'UTF8')),'hex') as sha256
 from group_names g left join structure s on s.group_name=g.group_name group by g.group_name
), summary as (
 select count(*) filter(where relkind in ('r','p')) as tables,
 count(*) filter(where relkind in ('r','p') and rls) as tables_with_rls,
 count(*) filter(where relkind in ('v','m')) as views
 from app_rel
)
select jsonb_build_object(
 'format','pintart-recovery-inventory-v1',
 'captured_at',statement_timestamp(),
 'postgres_major',current_setting('server_version_num')::integer/10000,
 'structure',(select jsonb_object_agg(group_name,jsonb_build_object('count',item_count,'sha256',sha256)) from fingerprints),
 'summary',(select to_jsonb(s) from summary s),
 'operational',jsonb_build_object(
    'auth_users',(select count(*) from auth.users),
    'auth_mfa_factors',(select count(*) from auth.mfa_factors),
    'storage_buckets',(select count(*) from storage.buckets),
    'storage_objects',(select count(*) from storage.objects),
    'active_cron_jobs',(select count(*) from cron.job where active),
    'cron_jobs',(select count(*) from cron.job)
 )
) as inventory;
