CREATE OR REPLACE FUNCTION pintart_private.inspiration_link_for_service(p jsonb,g jsonb,sid text)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path TO '' AS $fn$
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
   IF NOT coalesce(target->'allowedAddons','[]') ? aid THEN
     SELECT count(*),min(k) INTO matches,aid FROM jsonb_array_elements_text(coalesce(target->'allowedAddons','[]')) k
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
END $fn$;
REVOKE ALL ON FUNCTION pintart_private.inspiration_link_for_service(jsonb,jsonb,text) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION pintart_private.require_inspiration_addons(p jsonb,args jsonb)
RETURNS void LANGUAGE plpgsql STABLE SET search_path TO '' AS $fn$
DECLARE g jsonb; l jsonb; required jsonb; requested jsonb; item jsonb; ref text:=nullif(args->>'inspiration_id',''); sid text:=args->>'service_id';
BEGIN
 IF ref IS NULL OR left(ref,7)='upload:' THEN RETURN;END IF;
 SELECT value INTO g FROM jsonb_array_elements(coalesce(p->'gallery','[]')) WHERE value->>'id'=ref AND value->'active'='true'::jsonb;
 IF g IS NULL THEN RAISE EXCEPTION 'Inspiração indisponível.' USING errcode='22023';END IF;
 l:=pintart_private.inspiration_link_for_service(p,g,sid);
 IF (g ? 'inspirationLinks' OR nullif(g->>'serviceId','') IS NOT NULL) AND l IS NULL THEN RAISE EXCEPTION 'Inspiração incompatível.' USING errcode='22023';END IF;
 IF l IS NULL OR g->>'galleryRole' IS DISTINCT FROM 'inspiration' THEN RETURN;END IF;
 required:=pintart_private.booking_addon_lines(p,sid,(args->>'date')::date,l->'addons');
 requested:=pintart_private.booking_addon_lines(p,sid,(args->>'date')::date,coalesce(args->'addons','[]'));
 FOR item IN SELECT value FROM jsonb_array_elements(required) LOOP
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(requested) x WHERE x->>'id'=item->>'id' AND (x->>'qty')::int>=(item->>'qty')::int) THEN RAISE EXCEPTION 'Composição da inspiração incompleta.' USING errcode='22023'; END IF;
 END LOOP;
 FOR item IN SELECT value FROM jsonb_array_elements(requested) LOOP
 IF NOT pintart_private.is_repair_addon(pintart_private.linked_addon(p,sid,item->>'id')) AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(required) x WHERE x->>'id'=item->>'id' AND x->>'qty'=item->>'qty') THEN RAISE EXCEPTION 'A decoração desta inspiração já está definida. Somente reparos podem ser acrescentados.' USING errcode='22023'; END IF;
 END LOOP;
END $fn$;
CREATE OR REPLACE FUNCTION pintart_private.portal_inspiration(sid text, ref text, cid text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when ref is null or length(ref)>150 or cid is null or not exists(select 1 from pintart_core.services s where s.id=sid and s.active) then null
 when left(ref,7)='upload:' then (select left(u.title,150) from pintart_private.customer_inspiration_uploads u where u.id::text=substring(ref from 8) and (u.client_id=cid or u.published))
 else (select left(g.attributes->>'name',150) from pintart_core.flex_records g where g.collection='gallery' and g.row_id=ref and g.attributes->'active'='true'::jsonb
 and (case when g.attributes ? 'inspirationLinks' then pintart_private.inspiration_link_for_service((select payload from public.pintart_state where id=1),g.attributes,sid) is not null else (nullif(g.attributes->>'serviceId','') is null or g.attributes->>'serviceId'=sid) end)
 and g.attributes->>'image'~'^https://[^[:space:]]+$') end
$function$;

ALTER TABLE pintart_private.portal_changes ADD COLUMN IF NOT EXISTS revised_quote jsonb;
ALTER TABLE pintart_private.special_schedule_requests ADD COLUMN IF NOT EXISTS offer jsonb, ADD COLUMN IF NOT EXISTS customer_decision text;
CREATE OR REPLACE FUNCTION pintart_private.cancel_notice_hours(p jsonb,cid text)
RETURNS int LANGUAGE sql STABLE SET search_path TO '' AS $fn$
 SELECT coalesce((select (j->>'cancelNoticeHours')::int from jsonb_array_elements(p->'clients') j where j->>'id'=cid),case when coalesce(p#>>'{settings,cancelNoticeHours}','') ~ '^[0-9]{1,4}$' then least(8760,(p#>>'{settings,cancelNoticeHours}')::int) else 24 end)
$fn$;
CREATE OR REPLACE FUNCTION pintart_private.reschedule_quote(p jsonb,cid text,ap jsonb,d date)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path TO '' AS $fn$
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
  IF pintart_private.linked_addon(p,target,aid) IS NULL OR NOT coalesce(pintart_private.service_item(p,target)->'allowedAddons','[]') ? aid THEN
   SELECT count(*),min(k) INTO candidates,candidate FROM jsonb_array_elements_text(coalesce(pintart_private.service_item(p,target)->'allowedAddons','[]')) k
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
END $fn$;
REVOKE ALL ON FUNCTION pintart_private.reschedule_quote(jsonb,text,jsonb,date) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION pintart_private.portal_auto_cancel(aid text,rid uuid)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO '' AS $fn$
DECLARE cid text:=pintart_private.portal_identity();uid uuid:=auth.uid();prior jsonb;p jsonb;v int;a jsonb;r pintart_private.portal_changes%rowtype;disc numeric;
BEGIN
 IF cid IS NULL OR uid IS NULL THEN RAISE EXCEPTION 'Acesso negado.' USING errcode='42501';END IF;
 PERFORM 1 FROM pintart_private.state_head WHERE id=1 FOR UPDATE;
 SELECT payload,version INTO STRICT prior,v FROM public.pintart_state WHERE id=1;
 SELECT * INTO r FROM pintart_private.portal_changes WHERE id=rid AND client_id=cid AND owner_uid=uid AND appointment_id=aid AND kind='cancel' AND status='Solicitado' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Pedido inválido.' USING errcode='22023';END IF;
 SELECT value INTO a FROM jsonb_array_elements(prior->'appointments') WHERE value->>'id'=aid AND value->>'client'=cid AND value->>'status' IN ('Pendente','Confirmado');
 IF a IS NULL OR (a->>'date')::date+(a->>'time')::time < (now() at time zone 'America/Sao_Paulo')+make_interval(hours=>pintart_private.cancel_notice_hours(prior,cid)) THEN RETURN NULL; END IF;
 IF NOT pintart_private.portal_owner_ok(cid,uid) OR NOT pintart_core.snapshot_integrity() OR (select source_version from pintart_core.sync_cursor where id=1) IS DISTINCT FROM v THEN RAISE EXCEPTION 'Agenda desatualizada.' USING errcode='40001';END IF;
 disc:=pintart_private.cashback_discount(a);
 p:=jsonb_set(prior,'{appointments}',(select jsonb_agg(case when j->>'id'=aid then j||'{"status":"Cancelado"}'::jsonb else j end order by ord) from jsonb_array_elements(prior->'appointments') with ordinality items(j,ord)));
 IF disc>0 THEN p:=jsonb_set(p,'{clients}',(select jsonb_agg(case when j->>'id'=cid then j||jsonb_build_object('cashback',round((j->>'cashback')::numeric+disc,2)) else j end order by ord) from jsonb_array_elements(prior->'clients') with ordinality items(j,ord)));END IF;
 PERFORM pintart_private.validate_payload(p,prior);PERFORM pintart_private.validate_care_payload(p,prior);PERFORM pintart_private.validate_phone_format(p,prior);PERFORM pintart_private.validate_recurring_metadata(p,prior);PERFORM pintart_private.validate_finance_transition(p,prior);PERFORM pintart_private.validate_fiscal(p);PERFORM pintart_private.validate_directory(p,prior);PERFORM pintart_private.validate_stock_packages(p,prior);
 INSERT INTO pintart_private.state_backup(id,version,payload,original_updated_at,original_updated_by,captured_at) SELECT 1,v,prior,updated_at,updated_by,now() FROM pintart_private.state_head WHERE id=1 ON CONFLICT(id) DO UPDATE SET version=excluded.version,payload=excluded.payload,original_updated_at=excluded.original_updated_at,original_updated_by=excluded.original_updated_by,captured_at=excluded.captured_at;
 PERFORM pintart_core.sync_state(p,v+1);PERFORM pintart_core.sync_document_metadata(p);PERFORM pintart_private.enqueue_care(p,prior);
 IF NOT pintart_core.snapshot_integrity() OR pintart_core.reconstruct_state() IS DISTINCT FROM p THEN RAISE EXCEPTION 'Falha de integridade relacional.' USING errcode='23514';END IF;
 UPDATE pintart_private.state_head SET version=v+1,updated_at=now(),updated_by=(select id from auth.users where id=uid) WHERE id=1 AND version=v;
 IF NOT FOUND THEN RAISE EXCEPTION 'Agenda desatualizada.' USING errcode='40001';END IF;
 INSERT INTO pintart_private.audit(version,actor) VALUES(v+1,uid);
 UPDATE pintart_private.portal_changes SET status='Aprovado',decided_at=now(),decided_by=uid,applied_version=v+1 WHERE id=rid;
 PERFORM pintart_private.refresh_waitlist();
 RETURN jsonb_build_object('id',rid,'status','Aprovado','kind','cancel','appointment_id',aid,'automatic',true,'refund_pending',pintart_private.net_pix_advance(p,aid)>0);
END $fn$;
CREATE OR REPLACE FUNCTION pintart_private.portal_auto_reschedule(aid text,rid uuid)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO '' AS $fn$
DECLARE cid text:=pintart_private.portal_identity();uid uuid:=auth.uid();prior jsonb;p jsonb;v int;a jsonb;r pintart_private.portal_changes%rowtype;disc numeric;q jsonb;
BEGIN
 IF cid IS NULL OR uid IS NULL THEN RAISE EXCEPTION 'Acesso negado.' USING errcode='42501';END IF;
 PERFORM 1 FROM pintart_private.state_head WHERE id=1 FOR UPDATE;
 SELECT payload,version INTO STRICT prior,v FROM public.pintart_state WHERE id=1;
 SELECT * INTO r FROM pintart_private.portal_changes WHERE id=rid AND client_id=cid AND owner_uid=uid AND appointment_id=aid AND kind='reschedule' AND status='Solicitado' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Pedido inválido.' USING errcode='22023';END IF;
 SELECT value INTO a FROM jsonb_array_elements(prior->'appointments') WHERE value->>'id'=aid AND value->>'client'=cid AND value->>'status' IN ('Pendente','Confirmado');
 IF a IS NULL OR (a->>'date')::date+(a->>'time')::time < (now() at time zone 'America/Sao_Paulo')+make_interval(hours=>pintart_private.cancel_notice_hours(prior,cid)) THEN RETURN NULL; END IF;
 IF NOT pintart_private.portal_owner_ok(cid,uid) OR NOT pintart_core.snapshot_integrity() OR (select source_version from pintart_core.sync_cursor where id=1) IS DISTINCT FROM v THEN RAISE EXCEPTION 'Agenda desatualizada.' USING errcode='40001';END IF;
 q:=pintart_private.reschedule_quote(prior,cid,a,r.new_date);
 IF r.revised_quote IS DISTINCT FROM q OR NOT coalesce(pintart_private.portal_change_slot(prior,aid,r.new_date,r.new_time,(q->>'duration')::int),false) THEN RAISE EXCEPTION 'A composição ou horário mudou. Consulte novamente.' USING errcode='22023'; END IF;
 p:=jsonb_set(prior,'{appointments}',(select jsonb_agg(case when j->>'id'=aid then j||jsonb_build_object('service',q->>'service_id','date',r.new_date,'time',to_char(r.new_time,'HH24:MI'),'price',q->'price','duration',q->'duration','addons',q->'addons') else j end order by ord) from jsonb_array_elements(prior->'appointments') with ordinality items(j,ord)));
 UPDATE pintart_private.portal_changes SET status='Aprovado',decided_at=now(),decided_by=uid,applied_version=v+1 WHERE id=rid;
 PERFORM pintart_private.validate_payload(p,prior);PERFORM pintart_private.validate_care_payload(p,prior);PERFORM pintart_private.validate_phone_format(p,prior);PERFORM pintart_private.validate_recurring_metadata(p,prior);PERFORM pintart_private.validate_finance_transition(p,prior);PERFORM pintart_private.validate_fiscal(p);PERFORM pintart_private.validate_directory(p,prior);PERFORM pintart_private.validate_stock_packages(p,prior);
 INSERT INTO pintart_private.state_backup(id,version,payload,original_updated_at,original_updated_by,captured_at) SELECT 1,v,prior,updated_at,updated_by,now() FROM pintart_private.state_head WHERE id=1 ON CONFLICT(id) DO UPDATE SET version=excluded.version,payload=excluded.payload,original_updated_at=excluded.original_updated_at,original_updated_by=excluded.original_updated_by,captured_at=excluded.captured_at;
 PERFORM pintart_core.sync_state(p,v+1);PERFORM pintart_core.sync_document_metadata(p);PERFORM pintart_private.enqueue_care(p,prior);
 IF NOT pintart_core.snapshot_integrity() OR pintart_core.reconstruct_state() IS DISTINCT FROM p THEN RAISE EXCEPTION 'Falha de integridade relacional.' USING errcode='23514';END IF;
 UPDATE pintart_private.state_head SET version=v+1,updated_at=now(),updated_by=(select id from auth.users where id=uid) WHERE id=1 AND version=v;
 IF NOT FOUND THEN RAISE EXCEPTION 'Agenda desatualizada.' USING errcode='40001';END IF;
 INSERT INTO pintart_private.audit(version,actor) VALUES(v+1,uid);

 PERFORM pintart_private.refresh_waitlist();
 RETURN jsonb_build_object('id',rid,'status','Aprovado','kind','reschedule','appointment_id',aid,'automatic',true);
END $fn$;
REVOKE ALL ON FUNCTION pintart_private.portal_auto_reschedule(text,uuid) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION pintart_private.portal_workflow(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=(select auth.uid()); cid text; p jsonb; v integer; base jsonb; out_rows jsonb;
  r pintart_private.portal_changes%rowtype; a pintart_core.appointments%rowtype; ap jsonb;
  d date; t time; q jsonb; paid numeric; required numeric; amount numeric; k text;
  today date:=(now() at time zone 'America/Sao_Paulo')::date;
  admin_action boolean:=action in ('admin_list','admin_decide');
begin
  if action not in ('mine','pix_details','change_slots','change_request','withdraw_change','admin_list','admin_decide') then
    return pintart_private.portal_dispatch(action,args);
  end if;
  if uid is null then raise exception 'Entre na sua conta.' using errcode='42501'; end if;
  if admin_action then
    if not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2'
    then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501'; end if;
  else
    cid:=pintart_private.portal_identity();
    if cid is null then raise exception 'Conta não vinculada a uma cliente autorizada.' using errcode='42501'; end if;
  end if;
  if action in ('change_request','withdraw_change','admin_decide') then
    perform 1 from pintart_private.state_head where id=1 for update;
    select payload,version into strict p,v from public.pintart_state where id=1;
  else
    perform 1 from pintart_private.state_head where id=1 for share;
    select payload,version into strict p,v from public.pintart_state where id=1;
  end if;
  if not admin_action then
    cid:=pintart_private.portal_identity();
    if cid is null then raise exception 'Conta não vinculada a uma cliente autorizada.' using errcode='42501'; end if;
  end if;
  if action='mine' then
    base:=pintart_private.portal_dispatch('mine',args);
    select coalesce(jsonb_agg(x||jsonb_build_object(
      'signal_required',coalesce((apj->>'portalSignalRequired')::numeric,0),
      'signal_received',pintart_private.net_pix_advance(p,x->>'id'),
      'cancel_notice_hours',pintart_private.cancel_notice_hours(p,cid),'can_cancel_direct',x->>'status' in ('Pendente','Confirmado') and (x->>'date')::date+(x->>'time')::time>=(now() at time zone 'America/Sao_Paulo')+make_interval(hours=>pintart_private.cancel_notice_hours(p,cid)),
      'can_change',x->>'status' in ('Pendente','Confirmado') and (x->>'date')::date+(x->>'time')::time>now() at time zone 'America/Sao_Paulo'
        and not exists(select 1 from pintart_private.portal_changes c where c.appointment_id=x->>'id' and c.status='Solicitado'),
      'can_pix',pintart_private.portal_pix_config(p) and x->>'status' in ('Pendente','Confirmado') and (x->>'date')::date+(x->>'time')::time>now() at time zone 'America/Sao_Paulo'
        and (x->>'price')::numeric>0
        and not exists(select 1 from jsonb_array_elements(p->'ledger') l where l->>'pixAdvanceFor'=x->>'id')
        and not exists(select 1 from pintart_private.portal_changes c where c.appointment_id=x->>'id' and c.status='Solicitado' and c.kind='cancel')
    ) order by ord),'[]'::jsonb) into out_rows
    from jsonb_array_elements(base->'appointments') with ordinality as items(x,ord)
    join lateral (select j apj from jsonb_array_elements(p->'appointments') j where j->>'id'=x->>'id') t on true;
    base:=jsonb_set(base,'{appointments}',out_rows);
    select coalesce(jsonb_agg(x order by x->>'created_at' desc),'[]'::jsonb) into out_rows from (
      select jsonb_build_object('id',c.id,'appointment_id',c.appointment_id,'kind',c.kind,'service',s.name,
       'old_date',c.old_date,'old_time',to_char(c.old_time,'HH24:MI'),'date',coalesce(c.new_date,c.old_date),'time',to_char(coalesce(c.new_time,c.old_time),'HH24:MI'),
       'status',c.status,'created_at',c.created_at) x
      from pintart_private.portal_changes c join pintart_core.appointments a0 on a0.id=c.appointment_id
      join pintart_core.services s on s.id=a0.service_id
      where c.client_id=cid and a0.client_id=cid order by c.created_at desc limit 100
    ) z;
    return base||jsonb_build_object('changes',out_rows);
  elsif action='admin_list' then
    base:=pintart_private.portal_dispatch(action,args);
    select coalesce(jsonb_agg(x order by x->>'created_at'),'[]'::jsonb) into out_rows from (
      select jsonb_build_object('id',c.id,'kind',c.kind,'client',cl.name,'service',s.name,'date',coalesce(c.new_date,c.old_date),
        'time',to_char(coalesce(c.new_time,c.old_time),'HH24:MI'),'old_date',c.old_date,'old_time',to_char(c.old_time,'HH24:MI'),
        'price',coalesce((c.revised_quote->>'price')::numeric,a0.price),'duration',coalesce((c.revised_quote->>'duration')::int,a0.duration_minutes),'status',c.status,'created_at',c.created_at,
        'signal_received',pintart_private.net_pix_advance(p,a0.id),'appointment_id',a0.id) x
      from pintart_private.portal_changes c join pintart_core.appointments a0 on a0.id=c.appointment_id
      join pintart_core.clients cl on cl.id=a0.client_id join pintart_core.services s on s.id=a0.service_id
      where c.status='Solicitado' order by c.created_at limit 100
    ) z;
    return out_rows||base;
  elsif action='withdraw_change' then
    update pintart_private.portal_changes set status='Cancelado',decided_at=now(),decided_by=uid
      where id=(args->>'id')::uuid and client_id=cid and status='Solicitado';
    if not found then raise exception 'Solicitação não encontrada ou já finalizada.' using errcode='22023'; end if;
    return jsonb_build_object('status','Cancelado');
  elsif action='admin_decide' then
    select * into r from pintart_private.portal_changes where id=(args->>'id')::uuid for update;
    if not found then return pintart_private.portal_dispatch(action,args); end if;
    if r.status<>'Solicitado' then raise exception 'Solicitação já finalizada.' using errcode='22023'; end if;
    if args->>'decision'='reject' then
      update pintart_private.portal_changes set status='Recusado',decided_at=now(),decided_by=uid where id=r.id;
      return jsonb_build_object('status','Recusado','kind',r.kind);
    end if;
    if coalesce(args->>'decision','')<>'approve' then raise exception 'Decisão inválida.' using errcode='22023'; end if;
    if args->>'version' is null or (args->>'version')::integer<>v then raise exception 'Painel desatualizado. Recarregue.' using errcode='40001'; end if;
    select * into a from pintart_core.appointments where id=r.appointment_id and client_id=r.client_id;
    if a.id is null or a.status not in ('Pendente','Confirmado') or a.appointment_date<>r.old_date or a.start_time<>r.old_time
       or a.appointment_date+a.start_time<=now() at time zone 'America/Sao_Paulo' then raise exception 'Atendimento alterado, encerrado ou iniciado. Recuse este pedido.' using errcode='22023'; end if;
    if not pintart_private.portal_owner_ok(r.client_id,r.owner_uid) then raise exception 'Conta da cliente não está mais autorizada.' using errcode='22023'; end if;
    if r.kind='cancel' then
      if pintart_private.net_pix_advance(p,a.id)>0 then raise exception 'Registre o estorno integral do sinal no atendimento antes de aprovar.' using errcode='22023'; end if;
      select j into ap from jsonb_array_elements(p->'appointments') j where j->>'id'=a.id;
      if pintart_private.cashback_discount(ap)>0 then
        p:=jsonb_set(p,'{clients}',(select jsonb_agg(case when j->>'id'=a.client_id then j||jsonb_build_object('cashback',round((j->>'cashback')::numeric+pintart_private.cashback_discount(ap),2)) else j end order by ord) from jsonb_array_elements(p->'clients') with ordinality as items(j,ord)));
      end if;
      p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=a.id then j||'{"status":"Cancelado"}'::jsonb else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality as q(j,ord)));
    else
      select j into ap from jsonb_array_elements(p->'appointments') j where j->>'id'=a.id;
      q:=pintart_private.reschedule_quote(p,r.client_id,ap,r.new_date);
      if (r.revised_quote is not null and r.revised_quote is distinct from q)
        or (r.revised_quote is null and ((q->>'price')::numeric<>a.price or (q->>'duration')::int<>a.duration_minutes))
        or not coalesce(pintart_private.portal_change_slot(p,a.id,r.new_date,r.new_time,(q->>'duration')::int),false)
      then raise exception 'Novo horário, valor ou duração mudou. Recuse e trate manualmente.' using errcode='22023'; end if;
      p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=a.id then j||jsonb_build_object('service',q->>'service_id','date',r.new_date,'time',to_char(r.new_time,'HH24:MI'),'price',q->'price','duration',q->'duration','addons',q->'addons') else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality as items(j,ord)));
    end if;
    -- This record authorizes only this exact mutation at this exact version; rollback is atomic.
    update pintart_private.portal_changes set status='Aprovado',decided_at=now(),decided_by=uid,applied_version=v+1 where id=r.id;
    update public.pintart_state set payload=p,version=v+1 where id=1 and version=v;
    if not found then raise exception 'Painel desatualizado.' using errcode='40001'; end if;
    return jsonb_build_object('status','Aprovado','kind',r.kind,'appointment_id',a.id);
  end if;

  -- Every customer action below uses the linked customer's own current appointment.
  select * into a from pintart_core.appointments where id=args->>'appointment_id' and client_id=cid;
  if a.id is null or a.status not in ('Pendente','Confirmado') or a.appointment_date+a.start_time<=now() at time zone 'America/Sao_Paulo'
    then raise exception 'Atendimento não disponível para esta operação.' using errcode='22023'; end if;
  select j into ap from jsonb_array_elements(p->'appointments') j where j->>'id'=a.id;
  if action='pix_details' then
    if not pintart_private.portal_pix_config(p)
      or exists(select 1 from jsonb_array_elements(p->'ledger') l where l->>'pixAdvanceFor'=a.id)
      or exists(select 1 from pintart_private.portal_changes c where c.appointment_id=a.id and c.status='Solicitado' and c.kind='cancel')
    then raise exception 'Pix indisponível. Consulte o estúdio.' using errcode='22023'; end if;
    required:=coalesce((ap->>'portalSignalRequired')::numeric,0);
    if coalesce(args->>'kind','signal') not in ('full','signal') then raise exception 'Tipo de Pix inválido.' using errcode='22023';end if;
    amount:=case when args->>'kind'='full' then a.price-pintart_private.cashback_discount(ap) when required>0 then required else round((a.price-pintart_private.cashback_discount(ap))*(p#>>'{settings,signal}')::numeric/100,2) end;
    if amount<=0 or amount>a.price-pintart_private.cashback_discount(ap) then raise exception 'Valor do sinal indisponível. Consulte o estúdio.' using errcode='22023'; end if;
    return jsonb_build_object('amount',amount,'pixKey',p#>>'{settings,pix}','name',p#>>'{settings,pixName}','city',p#>>'{settings,pixCity}','required',required>0,'kind',coalesce(args->>'kind','signal'));
  end if;
  if exists(select 1 from pintart_private.portal_changes c where c.appointment_id=a.id and c.status='Solicitado')
    then raise exception 'Já existe uma solicitação de alteração pendente.' using errcode='22023'; end if;
  k:=case when action='change_slots' then 'reschedule' else args->>'kind' end;
  if coalesce(k,'') not in ('cancel','reschedule') then raise exception 'Operação inválida.' using errcode='22023'; end if;
  if k='reschedule' then
    d:=(args->>'date')::date;
    q:=pintart_private.reschedule_quote(p,cid,ap,d);
    if action='change_slots' then
      select coalesce(jsonb_agg(to_char(x,'HH24:MI') order by x),'[]'::jsonb) into out_rows
      from pintart_private.work_slot_starts(p,d,(q->>'duration')::int) x
      where pintart_private.portal_change_slot(p,a.id,d,x::time,(q->>'duration')::int)
       and (d<>a.appointment_date or x::time<>a.start_time);
      return q||jsonb_build_object('slots',out_rows);
    end if;
    if coalesce(args->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário inválido.' using errcode='22023'; end if;
    if (args->>'confirmed_price')::numeric is distinct from (q->>'price')::numeric or (args->>'confirmed_duration')::int is distinct from (q->>'duration')::int then raise exception 'Confirme novamente o valor e tempo atualizados.' using errcode='22023'; end if;
    t:=(args->>'time')::time;
    if (d=a.appointment_date and t=a.start_time) or not coalesce(pintart_private.portal_change_slot(p,a.id,d,t,(q->>'duration')::int),false)
      then raise exception 'Novo horário indisponível.' using errcode='22023'; end if;
  end if;
  if a.appointment_date+a.start_time < (now() at time zone 'America/Sao_Paulo')+make_interval(hours=>pintart_private.cancel_notice_hours(p,cid)) and (select count(*) from pintart_private.portal_changes c where c.client_id=cid and c.status='Solicitado')>=3
    then raise exception 'Limite de solicitações atingido. Aguarde o estúdio.' using errcode='22023'; end if;
  insert into pintart_private.portal_changes(owner_uid,client_id,appointment_id,kind,old_date,old_time,new_date,new_time,revised_quote)
   values(uid,cid,a.id,k,a.appointment_date,a.start_time,d,t,case when k='reschedule' then q else null end) returning * into r;
  if k='cancel' then q:=pintart_private.portal_auto_cancel(a.id,r.id);if q is not null then return q;end if;end if;
  if k='reschedule' then q:=pintart_private.portal_auto_reschedule(a.id,r.id);if q is not null then return q;end if;end if;
  return jsonb_build_object('id',r.id,'status',r.status,'kind',r.kind);
end $function$;
CREATE OR REPLACE FUNCTION pintart_private.customer_workspace(token text, action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s pintart_private.phone_portal_session%rowtype; c pintart_core.clients%rowtype; d pintart_private.customer_details%rowtype;
 u pintart_private.customer_inspiration_uploads%rowtype; cid text; admin boolean:=false; out jsonb; ident jsonb; proposed jsonb;
 nm text; ph text; dob date; em text; cpfval text; en text; ep text; delta numeric; why text; raw bytea; ref_kind text; sid text;
 p jsonb; v integer; vals jsonb; keyid uuid; expected numeric; offer_data jsonb; base_amount numeric; surcharge numeric; mode text;
begin
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>220000 then raise exception 'Dados inválidos.' using errcode='22023';end if;
 if left(coalesce(action,''),6)='admin_' then
  if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
  admin:=true; cid:=args->>'client_id';
 else
  if coalesce(token,'')!~'^[a-f0-9]{64}$' then return jsonb_build_object('session_expired',true);end if;
  select * into s from pintart_private.phone_portal_session where token_hash=sha256(convert_to(token,'UTF8')) for update;
  if not found or s.expires_at<=now() or s.last_used<=now()-interval '30 minutes' or not pintart_private.phone_portal_link_ok(s.client_id,s.user_id,s.revision,s.identity_hash)
  then return jsonb_build_object('session_expired',true);end if;
  cid:=s.client_id;
  update pintart_private.phone_portal_session set last_used=now() where token_hash=s.token_hash;
 end if;
 if cid is not null then select * into c from pintart_core.clients where id=cid;if not found then raise exception 'Cadastro indisponível.' using errcode='22023';end if;end if;
 if action='special_list' and not admin then
  return coalesce((select jsonb_agg(to_jsonb(r)-'client_id' order by r.created_at desc) from pintart_private.special_schedule_requests r where r.client_id=cid),'[]'::jsonb);
 elsif action='special_submit' and not admin then
  if coalesce(args->>'date','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or coalesce(args->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or length(trim(coalesce(args->>'message',''))) not between 3 and 500 then raise exception 'Informe data, horário e motivo do pedido.' using errcode='22023';end if;
  if (args->>'date')::date+(args->>'time')::time <= (now() at time zone 'America/Sao_Paulo') or (args->>'date')::date > (now() at time zone 'America/Sao_Paulo')::date+730 then raise exception 'Escolha um horário futuro nos próximos 24 meses.' using errcode='22023';end if;
  if (select count(*) from pintart_private.special_schedule_requests r where r.client_id=cid and r.status='Pendente')>=10 then raise exception 'Aguarde a resposta aos seus pedidos pendentes.' using errcode='22023';end if;
  insert into pintart_private.special_schedule_requests(client_id,desired_date,desired_time,message) values(cid,(args->>'date')::date,(args->>'time')::time,trim(args->>'message')) on conflict (client_id,desired_date,desired_time) where status='Pendente' do nothing;
  if not found then raise exception 'Já existe um pedido pendente para este horário.' using errcode='22023';end if;
  return jsonb_build_object('ok',true);
 elsif action='admin_special_list' and admin then
  return coalesce((select jsonb_agg(to_jsonb(r)||jsonb_build_object('client',cl.name,'phone',cl.phone) order by (r.status='Pendente') desc,r.created_at desc) from pintart_private.special_schedule_requests r join pintart_core.clients cl on cl.id=r.client_id),'[]'::jsonb);
 elsif action='admin_special_reply' and admin then
  if coalesce(args->>'status','') not in ('Aprovado','Recusado','Respondido') or length(trim(coalesce(args->>'reply',''))) not between 2 and 1000 then raise exception 'Informe uma resposta válida.' using errcode='22023';end if;
  IF args->>'status'='Aprovado' THEN
   base_amount:=(args->>'base_amount')::numeric; surcharge:=(args->>'surcharge')::numeric; mode:=args->>'surcharge_kind';
   IF base_amount IS NULL OR base_amount<=0 OR base_amount>100000 OR surcharge IS NULL OR surcharge<0 OR surcharge>100000 OR coalesce(mode,'') NOT IN ('percent','fixed') OR (mode='percent' AND surcharge>1000) THEN RAISE EXCEPTION 'Informe valor e acréscimo válidos.' USING errcode='22023'; END IF;
   offer_data:=jsonb_build_object('base_amount',base_amount,'surcharge',surcharge,'kind',mode,'total',round(base_amount+case when mode='percent' then base_amount*surcharge/100 else surcharge end,2));
  END IF;
  update pintart_private.special_schedule_requests set status=args->>'status',reply=trim(args->>'reply'),responded_at=now(),offer=offer_data where id=(args->>'id')::uuid and status='Pendente';
  if not found then raise exception 'Pedido já respondido ou não encontrado.' using errcode='22023';end if;
  return jsonb_build_object('ok',true);
 elsif action='special_decision' and not admin then
  IF coalesce(args->>'decision','') NOT IN ('Aceita','Recusada') THEN RAISE EXCEPTION 'Decisão inválida.' USING errcode='22023'; END IF;
  UPDATE pintart_private.special_schedule_requests SET customer_decision=args->>'decision' WHERE id=(args->>'id')::uuid AND client_id=cid AND offer IS NOT NULL AND status='Aprovado' AND customer_decision IS NULL AND desired_date+desired_time>now() at time zone 'America/Sao_Paulo';
  IF NOT FOUND THEN RAISE EXCEPTION 'Proposta indisponível ou já respondida.' USING errcode='22023'; END IF;
  INSERT INTO pintart_private.portal_activity(client_id,kind,title,message) VALUES(cid,'special_schedule_requests','Proposta de horário especial','Proposta '||(args->>'decision'));
  return jsonb_build_object('ok',true);
 elsif admin and action='admin_balances' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',cl.id,'name',cl.name)||pintart_private.customer_balance_summary(cl.id) order by cl.name) from pintart_core.clients cl),'[]'::jsonb);
 elsif admin and action='admin_pending' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',cl.id,'name',cl.name,'requested_at',det.updated_at) order by det.updated_at) from pintart_private.customer_details det join pintart_core.clients cl on cl.id=det.client_id where det.pending is not null),'[]'::jsonb);
 elsif action in ('profile','admin_profile') then
  if cid is null then raise exception 'Selecione a cliente.' using errcode='22023';end if;
  select * into d from pintart_private.customer_details where client_id=cid;
  return pintart_private.customer_identity_fields(c)||jsonb_build_object('cpf',case when admin then d.cpf when d.cpf is not null then '***.***.***-'||right(d.cpf,2) else null end,
  'emergency_name',coalesce(d.emergency_name,''),'emergency_phone',coalesce(d.emergency_phone,''),'pending',case when admin then d.pending else d.pending->'new' end,
  'financial',pintart_private.customer_balance_summary(cid));
 elsif action in ('profile_save','admin_details_save') then
  if cid is null then raise exception 'Selecione a cliente.' using errcode='22023';end if;
  select * into c from pintart_core.clients where id=cid for update;
  select * into d from pintart_private.customer_details where client_id=cid for update;
  cpfval:=nullif(regexp_replace(coalesce(args->>'cpf',''),'[^0-9]','','g'),'');
  if cpfval is not null and not pintart_private.valid_profile_cpf(cpfval) then raise exception 'CPF inválido.' using errcode='22023';end if;
  if args->>'cpf' is not null and cpfval is null and trim(args->>'cpf')<>'' then raise exception 'CPF inválido.' using errcode='22023';end if;
  en:=trim(coalesce(args->>'emergency_name',''));ep:=trim(coalesce(args->>'emergency_phone',''));
  if ep<>'' then ep:=pintart_private.phone_login_normalize(ep);end if;
  if length(en)>120 or ep is null or ((en='')<>(ep='')) then raise exception 'Informe nome e telefone válidos do contato de emergência (ou deixe ambos vazios).' using errcode='22023';end if;
  if not admin then
   nm:=trim(coalesce(args->>'name',''));ph:=pintart_private.phone_login_normalize(args->>'phone');
   em:=lower(trim(coalesce(args->>'email','')));
   if length(nm) not between 3 and 120 or ph is null or coalesce(args->>'birth','')!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
    or length(em)>254 or (em<>'' and (em!~'^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' or em like '%.invalid')) then raise exception 'Confira nome, telefone, nascimento e e-mail.' using errcode='22023';end if;
   begin dob:=(args->>'birth')::date;exception when others then raise exception 'Data de nascimento inválida.' using errcode='22023';end;
   if dob<date '1900-01-01' or dob>(now() at time zone 'America/Sao_Paulo')::date then raise exception 'Data de nascimento inválida.' using errcode='22023';end if;
   ident:=pintart_private.customer_identity_fields(c);
   proposed:=jsonb_build_object('name',nm,'phone',ph,'birth',dob,'email',em);
   if ident is distinct from proposed then
    if exists(select 1 from pintart_core.clients cl where cl.id<>cid and (cl.phone=ph or (em<>'' and cl.email=em) or (lower(trim(cl.name))=lower(nm) and cl.birth_date=dob)))
     then raise exception 'Não foi possível solicitar os dados. Verifique com o estúdio.' using errcode='22023';end if;
    vals:=jsonb_build_object('base',ident,'new',proposed,'request_id',gen_random_uuid());
   else vals:=null;end if;
  else vals:=d.pending;end if;
  -- A blank CPF on the customer form means retain the masked document. Master may explicitly clear.
  if not admin and cpfval is null then cpfval:=d.cpf;end if;
  begin
   insert into pintart_private.customer_details(client_id,cpf,emergency_name,emergency_phone,pending)
   values(cid,cpfval,en,ep,vals)
   on conflict(client_id) do update set cpf=excluded.cpf,emergency_name=excluded.emergency_name,emergency_phone=excluded.emergency_phone,pending=excluded.pending,updated_at=now();
  exception when unique_violation then raise exception 'Não foi possível salvar o CPF. Verifique com o estúdio.' using errcode='22023';end;
  return jsonb_build_object('ok',true,'pending',vals is not null);
 elsif admin and action in ('admin_approve_profile','admin_reject_profile') then
  if cid is null then raise exception 'Selecione a cliente.' using errcode='22023';end if;
  perform 1 from pintart_private.state_head where id=1 for update;
  select * into c from pintart_core.clients where id=cid;
  select * into d from pintart_private.customer_details where client_id=cid for update;
  if d.pending is null or d.pending->>'request_id' is distinct from args->>'request_id' then raise exception 'Pedido atualizado. Consulte novamente.' using errcode='22023';end if;
  if action='admin_approve_profile' then
   if pintart_private.customer_identity_fields(c) is distinct from d.pending->'base' then raise exception 'Cadastro alterado desde o pedido. Recuse e solicite novo envio.' using errcode='22023';end if;
   proposed:=d.pending->'new';ph:=proposed->>'phone';em:=proposed->>'email';dob:=(proposed->>'birth')::date;nm:=proposed->>'name';
   if exists(select 1 from pintart_core.clients cl where cl.id<>cid and (cl.phone=ph or (em<>'' and cl.email=em) or (lower(trim(cl.name))=lower(nm) and cl.birth_date=dob)))
    or exists(select 1 from auth.users au join pintart_private.admins ad on ad.user_id=au.id where lower(au.email)=em) then raise exception 'Conflito de cadastro. Verifique os dados.' using errcode='22023';end if;
   if em='' then em:=case when c.email like '%@pintart.invalid' then c.email else 'portal-'||cid||'@pintart.invalid' end;end if;
   select payload,version into p,v from public.pintart_state where id=1;
   select jsonb_agg(case when j->>'id'=cid then
    j||jsonb_build_object('name',nm,'phone',ph,'birth',dob,'email',em)
    ||case when c.email is distinct from em then '{"emailNotifications":false,"maintenanceEmailConsent":false}'::jsonb else '{}'::jsonb end
    ||case when c.phone is distinct from ph then '{"consent":false}'::jsonb else '{}'::jsonb end
    else j end order by ord) into vals from jsonb_array_elements(p->'clients') with ordinality x(j,ord);
   out:=pintart_private.admin_state_dispatch('save',jsonb_build_object('version',v,'patch',jsonb_build_object('clients',vals),'remove','[]'::jsonb));
   -- A changed phone/birth invalidates existing sessions via the existing identity fingerprint.
   -- Legacy email links cannot authenticate when their bound email no longer matches the client.
  else out:=jsonb_build_object('ok',true);end if;
  update pintart_private.customer_details set pending=null,updated_at=now() where client_id=cid;
  return out;
 elsif action='overview' then
  return pintart_private.customer_balance_summary(cid)||jsonb_build_object('cashback',c.cashback,'appointments',coalesce((
    select jsonb_agg(jsonb_build_object('id',a.id,'service',sv.name,'date',a.appointment_date,'time',to_char(a.start_time,'HH24:MI'),'price',a.price,'status',a.status) order by a.appointment_date,a.start_time)
    from (select * from pintart_core.appointments where client_id=cid and status in ('Pendente','Confirmado') and appointment_date+start_time>=now() at time zone 'America/Sao_Paulo' order by appointment_date,start_time limit 30) a
    join pintart_core.services sv on sv.id=a.service_id),'[]'::jsonb));
 elsif admin and action in ('admin_balance','admin_balance_add') then
  if cid is null then raise exception 'Selecione a cliente.' using errcode='22023';end if;
  if action='admin_balance_add' then
   perform pg_advisory_xact_lock(hashtextextended('pintart_balance:'||cid,0));
   if coalesce(args->>'amount','')!~'^-?[0-9]{1,8}(\.[0-9]{1,2})?$' then raise exception 'Valor inválido.' using errcode='22023';end if;
   delta:=(args->>'amount')::numeric;why:=trim(coalesce(args->>'reason',''));
   if delta=0 or length(why) not between 1 and 300 then raise exception 'Informe um valor e motivo.' using errcode='22023';end if;
   keyid:=(args->>'event_id')::uuid;
   if exists(select 1 from pintart_private.customer_balance_events ev where ev.id=keyid and (ev.client_id<>cid or ev.amount<>delta or ev.reason<>why)) then raise exception 'Evento inválido.' using errcode='22023';end if;
   if not exists(select 1 from pintart_private.customer_balance_events where id=keyid) then
    expected:=(args->>'expected_balance')::numeric;
    if expected is distinct from (pintart_private.customer_balance_summary(cid)->>'balance')::numeric then raise exception 'Saldo alterado. Atualize antes de registrar.' using errcode='22023';end if;
    insert into pintart_private.customer_balance_events(id,client_id,amount,reason,actor) values(keyid,cid,delta,why,auth.uid());
   end if;
  end if;
  return pintart_private.customer_balance_summary(cid)||jsonb_build_object('events',coalesce((select jsonb_agg(jsonb_build_object('id',z.id,'amount',z.amount,'reason',z.reason,'created_at',z.created_at) order by z.created_at desc) from (select * from pintart_private.customer_balance_events where client_id=cid order by created_at desc limit 100) z),'[]'::jsonb));
 elsif action='inspirations' then
  return jsonb_build_object(
    'studio',coalesce((select jsonb_agg(jsonb_build_object('id',row_id,'kind','studio','title',left(attributes->>'name',150),'caption',left(attributes->>'desc',2000),'category',left(attributes->>'cat',60),'service_id',case when exists(select 1 from pintart_core.services sv where sv.id=attributes->>'serviceId' and sv.active) then attributes->>'serviceId' else null end,'service_example',nullif(attributes->>'serviceId','') is not null and coalesce(attributes->>'galleryRole','')<>'inspiration','service_linked',nullif(attributes->>'serviceId','') is not null or attributes ? 'inspirationLinks','inspiration_links',case when attributes ? 'inspirationLinks' then attributes->'inspirationLinks' else null end,'inspiration_addons',coalesce(attributes->'inspirationAddons','[]'::jsonb),'image',case when attributes->>'image'~'^https://[^[:space:]]+$' then left(attributes->>'image',2000) else '' end) order by ordinal) from pintart_core.flex_records where collection='gallery' and attributes->'active'='true'::jsonb),'[]'::jsonb),
    'shared',coalesce((select jsonb_agg(jsonb_build_object('id',id,'kind','shared','title',title,'caption',caption) order by created_at desc) from (select * from pintart_private.customer_inspiration_uploads where published order by created_at desc limit 100) z),'[]'::jsonb),
    'uploads',coalesce((select jsonb_agg(jsonb_build_object('id',id,'kind','upload','title',title,'caption',caption,'published',published,'allow_publish',allow_publish) order by created_at desc) from pintart_private.customer_inspiration_uploads where client_id=cid),'[]'::jsonb),
    'favorites',coalesce((select jsonb_agg(jsonb_build_object('id',f.source_id,'kind',f.kind) order by f.created_at desc) from pintart_private.customer_inspiration_favorites f where f.client_id=cid),'[]'::jsonb));
 elsif action='favorite' then
  ref_kind:=args->>'kind';sid:=args->>'id';
  if coalesce(ref_kind,'') not in ('studio','shared') or sid is null or length(sid)>150 then raise exception 'Referência inválida.' using errcode='22023';end if;
  if args->'save'='false'::jsonb then delete from pintart_private.customer_inspiration_favorites f where f.client_id=cid and f.kind=ref_kind and f.source_id=sid;
  else
   if not ((ref_kind='studio' and exists(select 1 from pintart_core.flex_records where collection='gallery' and row_id=sid and attributes->'active'='true'::jsonb))
    or (ref_kind='shared' and exists(select 1 from pintart_private.customer_inspiration_uploads where id::text=sid and published))) then raise exception 'Referência indisponível.' using errcode='22023';end if;
   if (select count(*) from pintart_private.customer_inspiration_favorites where client_id=cid)>=100 then raise exception 'Limite de 100 referências salvas.' using errcode='22023';end if;
   insert into pintart_private.customer_inspiration_favorites(client_id,kind,source_id) values(cid,ref_kind,sid) on conflict do nothing;
  end if;
  return jsonb_build_object('ok',true);
 elsif action='upload' then
  nm:=trim(coalesce(args->>'title',''));why:=trim(coalesce(args->>'caption',''));
  if length(nm) not between 1 and 120 or length(why)>500 or coalesce(args->>'photo','')!~'^[A-Za-z0-9+/=]+$' then raise exception 'Foto ou descrição inválida.' using errcode='22023';end if;
  begin raw:=decode(args->>'photo','base64');exception when others then raise exception 'Foto inválida.' using errcode='22023';end;
  if octet_length(raw) not between 4 and 150000 or substring(raw from 1 for 3)<>decode('ffd8ff','hex') or substring(raw from octet_length(raw)-1 for 2)<>decode('ffd9','hex') then raise exception 'Envie uma imagem JPEG de até 150 KB.' using errcode='22023';end if;
  perform pg_advisory_xact_lock(hashtextextended('pintart_private_inspiration_quota',0));
  if (select count(*) from pintart_private.customer_inspiration_uploads where client_id=cid)>=12 or (select coalesce(sum(octet_length(photo)),0) from pintart_private.customer_inspiration_uploads)+octet_length(raw)>40000000
  then raise exception 'Limite de fotos atingido. Exclua uma foto antes de continuar.' using errcode='22023';end if;
  insert into pintart_private.customer_inspiration_uploads(client_id,title,caption,photo,allow_publish) values(cid,nm,why,raw,coalesce(args->'allow_publish'='true'::jsonb,false));
  return jsonb_build_object('ok',true);
 elsif action in ('image','admin_image') then
  select * into u from pintart_private.customer_inspiration_uploads where id::text=args->>'id' and (admin or client_id=cid or published);
  if not found then raise exception 'Imagem indisponível.' using errcode='22023';end if;
  return jsonb_build_object('photo',replace(encode(u.photo,'base64'),E'\n',''));
 elsif action='delete_upload' then
  delete from pintart_private.customer_inspiration_favorites where kind='shared' and source_id=args->>'id' and exists(select 1 from pintart_private.customer_inspiration_uploads where id::text=args->>'id' and client_id=cid);
  delete from pintart_private.customer_inspiration_uploads where id::text=args->>'id' and client_id=cid;
  if not found then raise exception 'Imagem indisponível.' using errcode='22023';end if;return jsonb_build_object('ok',true);
 elsif admin and action='admin_inspirations' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',u0.id,'client',cl.name,'title',u0.title,'caption',u0.caption,'allow_publish',u0.allow_publish,'published',u0.published,'created_at',u0.created_at) order by u0.created_at desc)
   from (select * from pintart_private.customer_inspiration_uploads where cid is null or client_id=cid order by created_at desc limit 200) u0 join pintart_core.clients cl on cl.id=u0.client_id),'[]'::jsonb);
 elsif admin and action='admin_publish' then
  select * into u from pintart_private.customer_inspiration_uploads where id::text=args->>'id' for update;
  if not found or (args->'publish'='true'::jsonb and not u.allow_publish) then raise exception 'Imagem indisponível ou sem autorização para publicar.' using errcode='22023';end if;
  update pintart_private.customer_inspiration_uploads set published=coalesce(args->'publish'='true'::jsonb,false) where id=u.id;
  return jsonb_build_object('ok',true);
 end if;
 raise exception 'Operação inválida.' using errcode='22023';
end $function$;
DO $fn$ BEGIN
 IF pintart_private.cancel_notice_hours('{"settings":{"cancelNoticeHours":48},"clients":[{"id":"a"},{"id":"b","cancelNoticeHours":72}]}'::jsonb,'a')<>48 OR pintart_private.cancel_notice_hours('{"settings":{"cancelNoticeHours":48},"clients":[{"id":"b","cancelNoticeHours":72}]}'::jsonb,'b')<>72 THEN RAISE EXCEPTION 'Invalid policy'; END IF;
END $fn$;

CREATE OR REPLACE FUNCTION pintart_private.portal_change_slot(p jsonb,aid text,d date,t time,dur integer)
RETURNS boolean LANGUAGE sql STABLE SET search_path TO '' AS $fn$
 SELECT t IS NOT NULL AND d+t>now() at time zone 'America/Sao_Paulo'
 AND pintart_private.slot_fits_work_period(p,d,t,dur,true) AND NOT pintart_private.slot_is_blocked(p,d,t,dur)
 AND NOT EXISTS(SELECT 1 FROM pintart_core.appointments a WHERE a.id<>aid AND a.status IN ('Pendente','Confirmado','Concluído') AND a.slot && tsrange(d+t,d+t+dur*interval '1 minute','[)'))
 AND NOT EXISTS(SELECT 1 FROM pintart_private.portal_requests r WHERE r.status='Solicitado' AND r.appointment_date=d AND tsrange(d+r.start_time,d+r.start_time+r.duration_minutes*interval '1 minute','[)') && tsrange(d+t,d+t+dur*interval '1 minute','[)'))
 AND NOT EXISTS(SELECT 1 FROM pintart_private.portal_waitlist w CROSS JOIN LATERAL unnest(case when cardinality(w.offer_times)>0 then w.offer_times else array[to_char(w.offer_time,'HH24:MI')] end) z(ot)
 WHERE w.status='Ofertada' AND w.expires_at>now() AND coalesce(w.offer_date,w.desired_date)=d AND tsrange(d+z.ot::time,d+z.ot::time+w.offer_duration*interval '1 minute','[)') && tsrange(d+t,d+t+dur*interval '1 minute','[)'));
$fn$;

CREATE OR REPLACE FUNCTION pintart_private.portal_reschedule_transition_ok(old_rec jsonb,r jsonb)
RETURNS boolean LANGUAGE sql STABLE SET search_path TO '' AS $fn$
 SELECT old_rec->>'status' IN ('Pendente','Confirmado') AND EXISTS(
 SELECT 1 FROM pintart_private.portal_changes ch
 WHERE ch.appointment_id=old_rec->>'id' AND ch.client_id=old_rec->>'client'
 AND ch.kind='reschedule' AND ch.status='Aprovado' AND ch.revised_quote IS NOT NULL
 AND ch.applied_version=(SELECT version+1 FROM public.pintart_state WHERE id=1)
 AND ch.decided_by=auth.uid() AND ch.old_date=(old_rec->>'date')::date AND ch.old_time=(old_rec->>'time')::time
 AND r=old_rec||jsonb_build_object('service',ch.revised_quote->>'service_id','date',ch.new_date,'time',to_char(ch.new_time,'HH24:MI'),'price',ch.revised_quote->'price','duration',ch.revised_quote->'duration','addons',ch.revised_quote->'addons'));
$fn$;
REVOKE ALL ON FUNCTION pintart_private.portal_reschedule_transition_ok(jsonb,jsonb) FROM PUBLIC,anon,authenticated;
DO $fn$ DECLARE d text; original text:='and not pintart_private.admin_addon_adjustment_ok(p,old_rec,r) and'; BEGIN
 SELECT pg_get_functiondef('pintart_private.validate_payload(jsonb,jsonb)'::regprocedure) INTO d;
 IF strpos(d,original)=0 THEN RAISE EXCEPTION 'Validator drift';END IF;
 EXECUTE replace(d,original,'and not pintart_private.admin_addon_adjustment_ok(p,old_rec,r) and not pintart_private.portal_reschedule_transition_ok(old_rec,r) and');
END $fn$;
