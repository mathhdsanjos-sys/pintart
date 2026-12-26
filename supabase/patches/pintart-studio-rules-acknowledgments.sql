-- Studio rules are already managed in settings.portalRules and displayed in the customer portal.
-- Reuse the existing versioned acknowledgment ledger and booking gateway.
-- No data updates, no new permissions, and prior terms, notices and acceptances remain intact.
CREATE OR REPLACE FUNCTION pintart_private.portal_requirements(cid text)
RETURNS jsonb
LANGUAGE sql STABLE SET search_path='' AS $function$
 WITH items AS (
  SELECT j AS item FROM jsonb_array_elements(pintart_private.portal_term_items()) j
  UNION ALL
  SELECT jsonb_build_object('id','studio-rules','kind','term','title','Regras do estúdio','text',r.rule_text,
   'version',encode(sha256(convert_to(jsonb_build_array('studio-rules',r.rule_text)::text,'UTF8')),'hex'))
  FROM (
   SELECT left(coalesce(value#>>'{}',''),12000) AS rule_text
   FROM pintart_core.document_properties WHERE section='settings' AND property='portalRules'
  ) r WHERE r.rule_text ~ '[^[:space:]]'
  UNION ALL
  SELECT jsonb_build_object('id',m.row_id,'kind','notice','title',left(m.attributes->>'name',150),'text',left(m.attributes->>'text',4000),
   'version',encode(sha256(convert_to(jsonb_build_array(m.row_id,m.attributes->'name',m.attributes->'text',m.attributes->'start',m.attributes->'end')::text,'UTF8')),'hex'))
  FROM pintart_core.flex_records m WHERE m.collection='notices' AND m.attributes->'active'='true'::jsonb
   AND m.attributes->'mandatory'='true'::jsonb
   AND m.attributes->>'start'<=(now() at time zone 'America/Sao_Paulo')::date::text
   AND m.attributes->>'end'>=(now() at time zone 'America/Sao_Paulo')::date::text
 )
 SELECT coalesce(jsonb_agg(item ORDER BY item->>'kind' DESC,item->>'id'),'[]'::jsonb) FROM items
 WHERE NOT EXISTS(SELECT 1 FROM pintart_private.portal_acknowledgments a WHERE a.client_id=cid AND a.kind=item->>'kind' AND a.subject_id=item->>'id' AND a.version=item->>'version')
$function$;
