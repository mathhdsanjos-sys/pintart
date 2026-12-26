BEGIN;
CREATE OR REPLACE FUNCTION pintart_private.maintenance_replacement_id(p jsonb,sid text,elapsed integer)
RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path TO '' AS $fn$
DECLARE cur jsonb; nxt jsonb; category text; next_id text; seen text[]:=array[sid]; tier integer; next_tier integer;
BEGIN
 SELECT value INTO cur FROM jsonb_array_elements(coalesce(p->'services','[]')) WHERE value->>'id'=sid;
 category:=lower(btrim(coalesce(cur->>'cat',''))); tier:=coalesce((cur->>'max')::int,0);
 IF cur IS NULL OR category='' OR tier<=0 OR elapsed<=tier THEN RETURN NULL; END IF;
 -- Follow only Raquel's explicit replacement chain; never cross modalities or suggest a new application as maintenance.
 FOR i IN 1..100 LOOP
  next_id:=nullif(cur->>'replace','');
  IF next_id IS NULL OR next_id=ANY(seen) THEN RETURN NULL; END IF;
  seen:=array_append(seen,next_id);
  SELECT value INTO nxt FROM jsonb_array_elements(coalesce(p->'services','[]')) WHERE value->>'id'=next_id;
  IF nxt IS NULL OR lower(btrim(coalesce(nxt->>'cat','')))<>category OR nxt->'active' IS DISTINCT FROM 'true'::jsonb OR nxt->'addonOnly'='true'::jsonb THEN RETURN NULL; END IF;
  next_tier:=coalesce((nxt->>'max')::int,0);
  IF next_tier<=tier OR coalesce((nxt->>'maintenance')::int,0)<=0 THEN RETURN NULL; END IF;
  IF elapsed<=next_tier THEN RETURN next_id; END IF;
  cur:=nxt; tier:=next_tier;
 END LOOP;
 RETURN NULL;
END $fn$;
REVOKE ALL ON FUNCTION pintart_private.maintenance_replacement_id(jsonb,text,integer) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION pintart_private.portal_gateway(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare cid text; result jsonb; p jsonb; d date; sid text; reqs jsonb; revised jsonb; t jsonb; alt text; deadline jsonb; sv pintart_core.services%rowtype; cl pintart_core.clients%rowtype;
begin
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>12000 then raise exception 'Dados inválidos.' using errcode='22023';end if;
 if action='admin_events' then
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
 return coalesce((select jsonb_agg(x order by x->>'created_at' desc) from (select jsonb_build_object('id',e.id,'client',coalesce(c.name,'Cliente'),'client_id',e.client_id,'title',e.title,'message',e.message,'created_at',e.created_at) x from pintart_private.portal_activity e left join pintart_core.clients c on c.id=e.client_id order by e.created_at desc limit 250) z),'[]'::jsonb);
 end if;
 if action='admin_product_metrics' then return pintart_private.portal_product_report(args);end if;
 if action='product_event' then return pintart_private.portal_record_product(pintart_private.portal_identity(),args);end if;
 if action='admin_acceptances' then
  if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
  return coalesce((select jsonb_agg(q.item order by q.item->>'accepted_at' desc) from
    (select jsonb_build_object('name',c.name,'kind',a.kind,'content',a.content,'accepted_at',a.accepted_at) item from pintart_private.portal_acknowledgments a join pintart_core.clients c on c.id=a.client_id where (args->>'client_id' is null or c.id=args->>'client_id') order by a.accepted_at desc limit 250) q),'[]'::jsonb);
 end if;
 if action in ('requirements','accept_requirements','slots','request','wait_join','wait_accept','change_slots','change_request') then
  cid:=pintart_private.portal_identity();
  if cid is null then raise exception 'Acesso negado.' using errcode='42501';end if;
  if action in ('slots','request','wait_join','wait_accept','change_request') then perform 1 from pintart_private.state_head where id=1 for update;else perform 1 from pintart_private.state_head where id=1 for share;end if;
  reqs:=pintart_private.portal_requirements(cid);
  if action='requirements' then return reqs;end if;
  if action='accept_requirements' then
   perform pintart_private.portal_accept_items(cid,reqs,args->'accepted');return jsonb_build_object('ok',true);
  end if;
  if jsonb_array_length(reqs)>0 then raise exception 'Leia e confirme os termos e comunicados atualizados antes de agendar.' using errcode='22023';end if;
 end if;
 if action in ('slots','request','wait_join') and nullif(args->>'inspiration_id','') is not null then select payload into p from public.pintart_state where id=1;perform pintart_private.require_inspiration_addons(p,args);end if;
 if action in ('slots','request','wait_accept') then perform pintart_private.refresh_waitlist();end if;
 if action in ('slots','request') then
  d:=(args->>'date')::date;sid:=args->>'service_id';
  select payload into p from public.pintart_state where id=1;
  -- Return a deadline decision before a quote can fail on a shorter maintenance tier.
  if action='slots' then
   select * into sv from pintart_core.services where id=sid and active and pintart_private.portal_category_visible(p,sid);
   select * into cl from pintart_core.clients where id=cid;
   if sv.id is not null and cl.id is not null and pintart_private.service_item(p,sid)->'addonOnly' is distinct from 'true'::jsonb
      and sv.maximum_days>0 and cl.last_visit is not null and d>cl.last_visit+sv.maximum_days then
    deadline:=jsonb_build_object('elapsed_days',d-cl.last_visit,'maximum_days',sv.maximum_days,'last_valid_date',cl.last_visit+sv.maximum_days);
    alt:=pintart_private.maintenance_replacement_id(p,sid,d-cl.last_visit);
    if alt is not null and exists(select 1 from pintart_core.services a where a.id=alt and a.active and a.maximum_days>=d-cl.last_visit and pintart_private.portal_category_visible(p,a.id)) then
     begin
      t:=pintart_private.portal_quote(p,cid,alt,d);
      deadline:=deadline||jsonb_build_object('replacement',jsonb_build_object('id',alt,'name',t->>'name','price',t->'price','duration',t->'duration'));
     exception when sqlstate '22023' then
      -- The candidate must also satisfy the existing online booking rules.
      null;
     end;
    end if;
    return jsonb_build_object('maintenance_deadline',deadline,'replacement',deadline->'replacement','slots','[]'::jsonb);
   end if;
  end if;
  revised:=pintart_private.portal_price_item(sid,d);
  if action='request' and revised is not null and not exists(select 1 from pintart_private.portal_acknowledgments a where a.client_id=cid and a.kind='price' and a.subject_id=revised->>'id' and a.version=revised->>'version') then
   if args->>'price_ack' is distinct from revised->>'version' then raise exception 'Confirme a ciência do reajuste programado antes de solicitar o horário.' using errcode='22023';end if;
   insert into pintart_private.portal_acknowledgments(client_id,kind,subject_id,version,content) values(cid,'price',revised->>'id',revised->>'version',revised) on conflict(client_id,kind,subject_id,version) do nothing;
  end if;
 end if;
 result:=pintart_private.portal_loyalty_wait(action,args);
 if action='catalog' then select payload into p from public.pintart_state where id=1; return result||jsonb_build_object('content',pintart_private.portal_content(),'open_months',coalesce(p#>'{settings,openMonths}','["2026-12"]'::jsonb));end if;
 if action='slots' then
  if revised is not null and not exists(select 1 from pintart_private.portal_acknowledgments a where a.client_id=cid and a.kind='price' and a.subject_id=revised->>'id' and a.version=revised->>'version') then result:=result||jsonb_build_object('price_ack',revised);end if;
  if p#>'{settings,group}'='true'::jsonb and jsonb_array_length(coalesce(result->'slots','[]'::jsonb))>0 then
   select coalesce(jsonb_agg(x.time order by x.time),'[]'::jsonb) into t from jsonb_array_elements_text(result->'slots') x(time) where exists(
     select 1 from pintart_core.appointments a where a.appointment_date=d and a.status in ('Pendente','Confirmado')
      and (a.start_time+a.duration_minutes*interval '1 minute'=x.time::time or x.time::time+(result->>'duration')::int*interval '1 minute'=a.start_time));
   if jsonb_array_length(t)=0 then t:=jsonb_build_array(result->'slots'->0);end if;
   result:=result||jsonb_build_object('recommended',t);
  end if;
 end if;
 return result;
end $function$;

DO $test$
DECLARE p jsonb:='{"services":[{"id":"a","cat":"Alongamento","active":true,"max":14,"maintenance":14,"replace":"b"},{"id":"b","cat":"Alongamento","active":true,"max":21,"maintenance":21,"replace":"c"},{"id":"c","cat":"Alongamento","active":true,"max":28,"maintenance":28,"replace":"d"},{"id":"d","cat":"Blindagem","active":true,"max":35,"maintenance":35},{"id":"e","cat":"Alongamento","active":true,"max":0,"maintenance":28}]}';
BEGIN
 IF pintart_private.maintenance_replacement_id(p,'a',14) IS NOT NULL OR pintart_private.maintenance_replacement_id(p,'a',15) IS DISTINCT FROM 'b' OR pintart_private.maintenance_replacement_id(p,'a',21) IS DISTINCT FROM 'b' OR pintart_private.maintenance_replacement_id(p,'a',22) IS DISTINCT FROM 'c' OR pintart_private.maintenance_replacement_id(p,'a',29) IS NOT NULL THEN RAISE EXCEPTION 'Maintenance tier test failed';END IF;
 IF pintart_private.maintenance_replacement_id(jsonb_set(p,'{services,2,replace}','"e"'),'a',29) IS NOT NULL OR pintart_private.maintenance_replacement_id(jsonb_set(p,'{services,1,active}','false'),'a',15) IS NOT NULL OR pintart_private.maintenance_replacement_id(jsonb_set(p,'{services,0,replace}','"a"'),'a',15) IS NOT NULL THEN RAISE EXCEPTION 'Maintenance invalid replacement test failed';END IF;
END $test$;
COMMIT;
