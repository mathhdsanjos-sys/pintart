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
  'email_test_outbox',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.email_test_outbox t),'[]'::jsonb),
  'relationship_daily_pdf',coalesce((select jsonb_agg(to_jsonb(t) order by t.report_id) from pintart_private.relationship_daily_pdf t),'[]'::jsonb)
 );
 -- Preserve compatibility for the currently deployed v4 UI while no v5
 -- records exist. Once new records exist, never silently omit them.
 if jsonb_array_length(records->'relationship_daily_pdf')>0 then
 backup_version:=11;
 else
 records:=records-'relationship_daily_pdf';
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
 end if;
 result:=jsonb_build_object('source','cloud','scope','operational','schemaVersion',backup_version,'version',h.version,
  'capturedAt',statement_timestamp(),'payload',p,'records',records,
  'counts',(select jsonb_object_agg(k,jsonb_array_length(v)) from jsonb_each(records) e(k,v)));
 -- Keep an explicit size ceiling well below client-side encrypted-file limit.
 if octet_length(result::text)>60000000 then
   raise exception 'Cópia operacional muito grande. Solicite exportação administrativa do banco.' using errcode='54000';end if;
 return result;
end $function$;
