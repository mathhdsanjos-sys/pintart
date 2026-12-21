create or replace function pintart_private.email_worker() returns integer
language plpgsql security invoker set search_path='' as $$
declare o pintart_private.email_outbox%rowtype; payload jsonb; key text; remaining integer; n integer:=0; rid bigint;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('pintart_email_worker',0)) then return 0; end if;
 -- pg_net objects are owned by the hosted service; REVOKE may be ineffective.
 -- Do not access Vault or enqueue HTTP credentials while untrusted roles retain access.
 if has_schema_privilege('anon','net','usage') and has_table_privilege('anon','net.http_request_queue','select')
 or has_schema_privilege('authenticated','net','usage') and has_table_privilege('authenticated','net.http_request_queue','select')
 then return 0; end if;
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

