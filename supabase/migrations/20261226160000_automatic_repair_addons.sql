-- Automatic repair availability, without changing prices, service records or historic bookings.
CREATE OR REPLACE FUNCTION pintart_private.repair_normalized(v text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
 SELECT translate(lower(coalesce(v,'')), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc')
$$;
CREATE OR REPLACE FUNCTION pintart_private.repair_group(a jsonb)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
 SELECT CASE WHEN NOT coalesce(pintart_private.is_repair_addon(a),false) THEN ''
 WHEN pintart_private.repair_normalized(a->>'name') ~ '(canto|descolad)' THEN 'corner'
 WHEN pintart_private.repair_normalized(a->>'name') ~ '(reposi|quebrad)' THEN 'replacement'
 ELSE 'repair' END
$$;
CREATE OR REPLACE FUNCTION pintart_private.effective_addon_ids(p jsonb,sid text)
RETURNS jsonb LANGUAGE sql STABLE SET search_path TO '' AS $$
 WITH primary_service AS (
  SELECT s, coalesce(s->'allowedAddons','[]'::jsonb) AS ids,
    pintart_private.repair_normalized(coalesce(s->>'cat','')||' '||coalesce(s->>'name','')) ~ '(esmalta|troca de esmalte)'
    AND pintart_private.repair_normalized(s->>'name') !~ 'manutencao' AS polish
  FROM pintart_private.service_item(p,sid) s
  WHERE s->'addonOnly' IS DISTINCT FROM 'true'::jsonb
 ), available AS (
  SELECT a, a->>'id' AS aid, ps.ids, ps.polish,
    pintart_private.repair_group(a) AS grp,
    pintart_private.repair_group(a||coalesce(ps.s#>array['addonRates',a->>'id'],'{}'::jsonb)) AS linked_grp,
    CASE WHEN pintart_private.repair_normalized(a->>'name') ~ '(troca de esmalte|esmaltacao)' THEN 'polish'
         WHEN pintart_private.repair_normalized(a->>'name') ~ 'manutencao' THEN 'maintenance' ELSE 'generic' END AS scope
  FROM primary_service ps CROSS JOIN LATERAL jsonb_array_elements(p->'services') a
  WHERE a->>'id'<>sid AND a->'active'='true'::jsonb AND a->'addonOnly'='true'::jsonb AND NOT(a ? 'archivedAt')
    AND coalesce(ps.s#>array['addonRates',a->>'id','active'],'true'::jsonb)='true'::jsonb
 ), candidates AS (
  SELECT aid,grp,CASE WHEN grp<>'replacement' THEN 0 WHEN scope='generic' THEN 1
   WHEN scope=CASE WHEN polish THEN 'polish' ELSE 'maintenance' END THEN 0 ELSE 2 END AS rank
  FROM available a WHERE grp<>'' AND NOT(ids ? aid)
    AND NOT EXISTS(SELECT 1 FROM available b WHERE b.ids ? b.aid AND b.linked_grp=a.grp)
 ), ranked AS (
  SELECT aid,grp,rank,min(rank) OVER(PARTITION BY grp) min_rank,count(*) OVER(PARTITION BY grp,rank) peers
  FROM candidates WHERE rank<2
 )
 SELECT coalesce((SELECT ids FROM primary_service),'[]'::jsonb) ||
  coalesce((SELECT jsonb_agg(aid ORDER BY aid) FROM ranked WHERE rank=min_rank AND peers=1),'[]'::jsonb)
$$;
REVOKE ALL ON FUNCTION pintart_private.repair_normalized(text), pintart_private.repair_group(jsonb), pintart_private.effective_addon_ids(jsonb,text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION pintart_private.linked_addon(p jsonb, sid text, aid text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT a||coalesce((SELECT jsonb_object_agg(k,v) FROM jsonb_each(s#>array['addonRates',aid]) j(k,v) WHERE k IN ('name','price','duration','addonMax','active','applicationKind','rule')),'{}'::jsonb)
 FROM pintart_private.service_item(p,sid) s,pintart_private.service_item(p,aid) a
 WHERE a->'active'='true'::jsonb AND a->'addonOnly'='true'::jsonb AND NOT(a ? 'archivedAt')
 AND pintart_private.effective_addon_ids(p,sid)?aid AND coalesce(s#>array['addonRates',aid,'active'],'true'::jsonb)='true'::jsonb
$function$;
CREATE OR REPLACE FUNCTION pintart_private.booking_addon_lines(p jsonb, sid text, d date, chosen jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare item jsonb; a jsonb; s jsonb:=pintart_private.service_item(p,sid); lines jsonb:='[]'::jsonb; q integer; unit_price numeric; unit_duration integer;
begin
 if s is null or s->'addonOnly'='true'::jsonb then raise exception 'Selecione um procedimento principal.' using errcode='22023';end if;
 chosen:=coalesce(chosen,'[]'::jsonb);
 if jsonb_typeof(chosen)<>'array' or jsonb_array_length(chosen)>30 then raise exception 'Lista de adicionais inválida.' using errcode='22023';end if;
 for item in select value from jsonb_array_elements(chosen) loop
  if jsonb_typeof(item)<>'object' or jsonb_typeof(item->'id') is distinct from 'string'
   or jsonb_typeof(item->'qty') is distinct from 'number' or (item->>'qty')::numeric<>trunc((item->>'qty')::numeric)
   or (item->>'qty')::numeric not between 1 and 20 then raise exception 'Quantidade de adicional inválida.' using errcode='22023';end if;
  q:=(item->>'qty')::int;
  a:=pintart_private.linked_addon(p,sid,item->>'id');
  if a is null or a->'active' is distinct from 'true'::jsonb or a->'addonOnly' is distinct from 'true'::jsonb or a ? 'archivedAt'
    or a->>'id'=sid or not (pintart_private.effective_addon_ids(p,sid) ? (a->>'id'))
    or q>coalesce((a->>'addonMax')::int,1)
    or exists(select 1 from jsonb_array_elements(lines) z where z->>'id'=a->>'id') then
    raise exception 'Adicional incompatível, indisponível ou quantidade excedida.' using errcode='22023';
  end if;
  select (r->>'price')::numeric into unit_price from jsonb_array_elements(p->'revisions') r where r->>'service'=a->>'id' and (r->>'date')::date<=d order by r->>'date' desc limit 1;
  unit_price:=round(case when s#>array['addonRates',item->>'id'] is not null then (a->>'price')::numeric else coalesce(unit_price,(a->>'price')::numeric) end,2);unit_duration:=(a->>'duration')::int;
  lines:=lines||jsonb_build_array(jsonb_build_object('id',a->>'id','name',a->>'name','qty',q,'unitPrice',unit_price,'unitDuration',unit_duration,'recipe',coalesce(a->>'recipe',''),'kit',coalesce(a->>'kit','')));
 end loop;
 return coalesce((select jsonb_agg(x order by x->>'id') from jsonb_array_elements(lines) x),'[]'::jsonb);
end $function$;
CREATE OR REPLACE FUNCTION pintart_private.catalog_addon_config(p jsonb, sid text, d date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT jsonb_build_object('subcategory',coalesce(s->>'subcat',''),'addon_only',s->'addonOnly'='true'::jsonb,
 'maintenance_days',coalesce((s->>'maintenance')::int,0),'maximum_days',coalesce((s->>'max')::int,0),'reminder',left(coalesce(s->>'addonReminder',''),500),
 'addons',coalesce((select jsonb_agg(jsonb_build_object('id',a->>'id','name',a->>'name',
 'price',case when s#>array['addonRates',a->>'id'] is not null then (a->>'price')::numeric else coalesce((select (r->>'price')::numeric from jsonb_array_elements(p->'revisions') r where r->>'service'=a->>'id' and (r->>'date')::date<=d order by r->>'date' desc limit 1),(a->>'price')::numeric) end,
 'duration',(a->>'duration')::int,'max_qty',coalesce((a->>'addonMax')::int,1),'application_kind',a->>'applicationKind','rule',a->>'rule') order by a->>'name')
 from jsonb_array_elements_text(pintart_private.effective_addon_ids(p,sid)) aid cross join lateral pintart_private.linked_addon(p,sid,aid) a WHERE a is not null),'[]'::jsonb))
 FROM pintart_private.service_item(p,sid) s
$function$;
CREATE OR REPLACE FUNCTION pintart_private.inspiration_link_for_service(p jsonb, g jsonb, sid text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
DECLARE l jsonb; old_l jsonb; target jsonb:=pintart_private.service_item(p,sid); source jsonb; item jsonb; mapped jsonb; found_rows jsonb; aid text; matches int; result jsonb;
BEGIN
 SELECT value INTO l FROM jsonb_array_elements(pintart_private.inspiration_links(g)) WHERE value->>'serviceId'=sid;
 IF l IS NOT NULL THEN RETURN l;END IF;
 IF coalesce((target->>'max')::int,0)<=0 THEN RETURN NULL;END IF;
 FOR old_l IN SELECT value FROM jsonb_array_elements(pintart_private.inspiration_links(g)) LOOP
  source:=pintart_private.service_item(p,old_l->>'serviceId');
  IF coalesce((source->>'max')::int,0)<=0 OR (pintart_private.maintenance_replacement_id(p,source->>'id',(target->>'max')::int) IS DISTINCT FROM sid AND pintart_private.maintenance_replacement_id(p,sid,(source->>'max')::int) IS DISTINCT FROM source->>'id') THEN CONTINUE; END IF;
  mapped:='[]'::jsonb;
  FOR item IN SELECT value FROM jsonb_array_elements(coalesce(old_l->'addons','[]')) LOOP
   aid:=item->>'id';
   IF NOT pintart_private.effective_addon_ids(p,sid) ? aid THEN
     SELECT count(*),min(k) INTO matches,aid FROM jsonb_array_elements_text(pintart_private.effective_addon_ids(p,sid)) k
      WHERE lower(btrim(pintart_private.linked_addon(p,sid,k)->>'name'))=lower(btrim(pintart_private.linked_addon(p,source->>'id',item->>'id')->>'name'));
     IF matches<>1 THEN RETURN NULL; END IF;
   END IF;
   mapped:=mapped||jsonb_build_array(jsonb_build_object('id',aid,'qty',(item->>'qty')::int));
  END LOOP;
  BEGIN
   found_rows:=pintart_private.booking_addon_lines(p,sid,(now() at time zone 'America/Sao_Paulo')::date,mapped);
  EXCEPTION WHEN sqlstate '22023' THEN RETURN NULL;
  END;
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',j->'id','qty',j->'qty') ORDER BY j->>'id'),'[]') INTO mapped FROM jsonb_array_elements(found_rows) j;
  IF result IS NOT NULL AND result->'addons' IS DISTINCT FROM mapped THEN RETURN NULL;END IF;
  result:=jsonb_build_object('serviceId',sid,'addons',mapped);
 END LOOP;
 RETURN result;
END $function$;
CREATE OR REPLACE FUNCTION pintart_private.reschedule_quote(p jsonb, cid text, ap jsonb, d date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
DECLARE sid text:=ap->>'service'; target text; sv jsonb; cl pintart_core.clients%rowtype; row jsonb; aid text; candidate text; candidates int; chosen jsonb:='[]'; q jsonb; elapsed int; ref text:=nullif(ap->>'inspiration','');
BEGIN
 SELECT * INTO cl FROM pintart_core.clients WHERE id=cid;
 sv:=pintart_private.service_item(p,sid);
 IF coalesce((ap->>'extras')::int,0)>0 THEN RAISE EXCEPTION 'Este atendimento possui reparos antigos que exigem revisão pelo estúdio; nenhum item foi removido.' USING errcode='22023'; END IF;
 IF coalesce((sv->>'max')::int,0)>0 AND cl.last_visit IS NOT NULL THEN
  elapsed:=d-cl.last_visit;
  IF elapsed>(sv->>'max')::int THEN
   target:=pintart_private.maintenance_replacement_id(p,sid,elapsed);
   IF target IS NULL THEN RAISE EXCEPTION 'Não há manutenção compatível para esse intervalo. Escolha outra data ou fale com o estúdio.' USING errcode='22023'; END IF;
  ELSE
   SELECT j->>'id' INTO target FROM jsonb_array_elements(p->'services') j
    WHERE j->'active'='true'::jsonb AND coalesce((j->>'max')::int,0)>=elapsed AND coalesce((j->>'max')::int,0)>0 AND (j->>'max')::int<(sv->>'max')::int
      AND pintart_private.maintenance_replacement_id(p,j->>'id',(sv->>'max')::int)=sid AND pintart_private.portal_category_visible(p,j->>'id')
    ORDER BY (j->>'max')::int,j->>'id' LIMIT 1;
  END IF;
 END IF;
 target:=coalesce(target,sid);
 FOR row IN SELECT value FROM jsonb_array_elements(coalesce(ap->'addons','[]')) LOOP
  aid:=row->>'id';
  IF pintart_private.linked_addon(p,target,aid) IS NULL OR NOT pintart_private.effective_addon_ids(p,target) ? aid THEN
   SELECT count(*),min(k) INTO candidates,candidate FROM jsonb_array_elements_text(pintart_private.effective_addon_ids(p,target)) k
     WHERE lower(btrim(pintart_private.linked_addon(p,target,k)->>'name'))=lower(btrim(row->>'name'));
   IF candidates<>1 THEN RAISE EXCEPTION 'Adicional sem equivalente na nova manutenção. Nenhum item foi removido; fale com o estúdio.' USING errcode='22023'; END IF;
   aid:=candidate;
  END IF;
  chosen:=chosen||jsonb_build_array(jsonb_build_object('id',aid,'qty',(row->>'qty')::int));
 END LOOP;
 IF ref IS NOT NULL THEN PERFORM pintart_private.require_inspiration_addons(p,jsonb_build_object('inspiration_id',ref,'service_id',target,'date',d,'addons',chosen)); END IF;
 q:=pintart_private.portal_quote_addons(p,cid,target,d,chosen);
 IF (q->>'price')::numeric<pintart_private.net_pix_advance(p,ap->>'id')+pintart_private.cashback_discount(ap) OR (q->>'price')::numeric<coalesce((ap->>'portalSignalRequired')::numeric,0) THEN RAISE EXCEPTION 'Valor novo incompatível com o pagamento já registrado. Fale com o estúdio.' USING errcode='22023'; END IF;
 RETURN q||jsonb_build_object('service_id',target);
END $function$;

