\set ON_ERROR_STOP on
-- Isolated PostgreSQL database only. The test uses no real client data.
BEGIN;
CREATE SCHEMA pintart_private;
CREATE SCHEMA pintart_core;
CREATE TABLE pintart_core.document_properties(section text, property text, value jsonb, PRIMARY KEY(section,property));
CREATE TABLE pintart_core.flex_records(collection text,row_id text,attributes jsonb);
CREATE TABLE pintart_private.portal_acknowledgments(client_id text,kind text,subject_id text,version text,content jsonb,accepted_at timestamptz DEFAULT now(),UNIQUE(client_id,kind,subject_id,version));
CREATE FUNCTION pintart_private.portal_term_items() RETURNS jsonb LANGUAGE sql STABLE SET search_path='' AS $$ SELECT jsonb_build_array(jsonb_build_object('id','1','kind','term','text','Termo fictício','version',repeat('a',64))) $$;
CREATE FUNCTION pintart_private.portal_accept_items(cid text,expected jsonb,accepted jsonb) RETURNS void LANGUAGE plpgsql SET search_path='' AS $$
DECLARE i jsonb;
BEGIN
 IF jsonb_typeof(accepted) IS DISTINCT FROM 'array' OR jsonb_array_length(accepted)<>jsonb_array_length(expected)
 OR EXISTS(SELECT 1 FROM jsonb_array_elements(expected) x WHERE NOT accepted @> jsonb_build_array(jsonb_build_object('kind',x->>'kind','id',x->>'id','version',x->>'version'))) THEN
 RAISE EXCEPTION 'Confirme cada tópico e aviso atualizado.' USING errcode='22023';END IF;
 FOR i IN SELECT value FROM jsonb_array_elements(expected) LOOP
 INSERT INTO pintart_private.portal_acknowledgments(client_id,kind,subject_id,version,content) VALUES(cid,i->>'kind',i->>'id',i->>'version',i) ON CONFLICT(client_id,kind,subject_id,version) DO NOTHING;
 END LOOP;
END $$;
\ir ../supabase/patches/pintart-studio-rules-acknowledgments.sql
INSERT INTO pintart_core.document_properties VALUES('settings','portalRules',to_jsonb(''::text));
INSERT INTO pintart_private.portal_acknowledgments(client_id,kind,subject_id,version,content) VALUES('client-a','term','1',repeat('a',64),jsonb_build_object('text','Termo fictício'));
DO $$ DECLARE before_rules jsonb; pending jsonb; first_version text; new_version text;
BEGIN
 IF pintart_private.portal_requirements('client-a') <> '[]'::jsonb THEN RAISE EXCEPTION 'Empty rules should not request acknowledgment'; END IF;
 UPDATE pintart_core.document_properties SET value=to_jsonb(E'# Pagamento\nRegra fictícia.'::text) WHERE property='portalRules';
 pending:=pintart_private.portal_requirements('client-a');
 IF jsonb_array_length(pending)<>1 OR pending->0->>'id'<>'studio-rules' OR pending->0->>'text'<>E'# Pagamento\nRegra fictícia.' THEN RAISE EXCEPTION 'Published rules must be pending'; END IF;
 first_version:=pending->0->>'version';
 BEGIN
  PERFORM pintart_private.portal_accept_items('client-a',pending,'[]'::jsonb);
  RAISE EXCEPTION 'Missing confirmation was accepted';
 EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
 PERFORM pintart_private.portal_accept_items('client-a',pending,pending);
 IF pintart_private.portal_requirements('client-a')<>'[]'::jsonb OR (SELECT count(*) FROM pintart_private.portal_acknowledgments WHERE client_id='client-a')<>2 THEN RAISE EXCEPTION 'Initial acknowledgment not stored or history lost'; END IF;
 IF jsonb_array_length(pintart_private.portal_requirements('client-b'))<>2 THEN RAISE EXCEPTION 'Other client inherited science'; END IF;
 UPDATE pintart_core.document_properties SET value=to_jsonb(E'# Pagamento\nRegra fictícia atualizada.'::text) WHERE property='portalRules';
 pending:=pintart_private.portal_requirements('client-a');new_version:=pending->0->>'version';
 IF new_version=first_version OR jsonb_array_length(pending)<>1 THEN RAISE EXCEPTION 'New version did not require acknowledgment'; END IF;
 BEGIN
  PERFORM pintart_private.portal_accept_items('client-a',pending,jsonb_build_array(jsonb_build_object('kind','term','id','studio-rules','version',first_version)));
  RAISE EXCEPTION 'Old version accepted';
 EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
 PERFORM pintart_private.portal_accept_items('client-a',pending,pending);
 IF (SELECT count(*) FROM pintart_private.portal_acknowledgments WHERE client_id='client-a' AND subject_id='studio-rules')<>2 THEN RAISE EXCEPTION 'Science history was overwritten'; END IF;
 INSERT INTO pintart_core.flex_records VALUES('notices','n1',jsonb_build_object('active',true,'mandatory',true,'name','Aviso fictício','text','Aviso','start','2000-01-01','end','2099-01-01'));
 IF pintart_private.portal_requirements('client-a')->0->>'kind'<>'notice' THEN RAISE EXCEPTION 'Mandatory notice was broken'; END IF;
 UPDATE pintart_core.document_properties SET value=to_jsonb(E' \n '::text) WHERE property='portalRules';
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(pintart_private.portal_requirements('client-b')) x WHERE x->>'id'='studio-rules') THEN RAISE EXCEPTION 'Blank rules should not be required'; END IF;
 RAISE NOTICE 'PASS: mandatory current rules, invalid/old confirmations rejected, client isolation, previous history, notices and blank rules';
END $$;
ROLLBACK;
