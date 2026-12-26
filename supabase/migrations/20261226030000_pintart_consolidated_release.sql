BEGIN;
-- Permit arbitrary positive integer minutes for add-on services.
-- Primary services and complete appointments retain the existing minimum of 5.
-- Applies to the canonical validation and relational projection, not stored durations.
DO $migration$
DECLARE
  definition text;
  old_fragment constant text := $old$if (r->>'price')::numeric<0 or (r->>'duration')::numeric not between 5 and 1440$old$;
  new_fragment constant text := $new$if (r->>'price')::numeric<0 or (r->>'duration')::numeric not between (case when r->'addonOnly'='true'::jsonb then 1 else 5 end) and 1440$new$;
  constraint_definition text;
BEGIN
  SELECT pg_get_functiondef('pintart_private.validate_payload(jsonb,jsonb)'::regprocedure) INTO STRICT definition;
  IF (length(definition)-length(replace(definition,old_fragment,'')))/length(old_fragment) <> 1 THEN
    RAISE EXCEPTION 'Unexpected service duration validation; review before deployment.';
  END IF;
  SELECT pg_get_constraintdef(oid) INTO STRICT constraint_definition
  FROM pg_constraint WHERE conrelid='pintart_core.services'::regclass
    AND conname='services_duration_minutes_check';
  IF constraint_definition <> 'CHECK (((duration_minutes >= 5) AND (duration_minutes <= 1440)))' THEN
    RAISE EXCEPTION 'Unexpected relational duration constraint; review before deployment.';
  END IF;
  -- Preserve the complete existing validator, permissions, and all unrelated checks.
  EXECUTE replace(definition,old_fragment,new_fragment);
  -- The canonical JSON validator additionally distinguishes actual addonOnly from legacy secondary.
  ALTER TABLE pintart_core.services DROP CONSTRAINT services_duration_minutes_check;
  ALTER TABLE pintart_core.services ADD CONSTRAINT services_duration_minutes_check
    CHECK (duration_minutes BETWEEN 1 AND 1440 AND (duration_minutes >= 5 OR secondary));
END;
$migration$;


CREATE OR REPLACE FUNCTION pintart_private.linked_addon(p jsonb,sid text,aid text)
RETURNS jsonb LANGUAGE sql STABLE SET search_path TO '' AS $fn$
 SELECT a||coalesce((SELECT jsonb_object_agg(k,v) FROM jsonb_each(s#>array['addonRates',aid]) j(k,v) WHERE k IN ('name','price','duration','addonMax','active','applicationKind','rule')),'{}'::jsonb)
 FROM pintart_private.service_item(p,sid) s,pintart_private.service_item(p,aid) a
 WHERE a->'active'='true'::jsonb AND a->'addonOnly'='true'::jsonb AND NOT(a ? 'archivedAt')
 AND coalesce(s->'allowedAddons','[]'::jsonb)?aid AND coalesce(s#>array['addonRates',aid,'active'],'true'::jsonb)='true'::jsonb
$fn$;
REVOKE ALL ON FUNCTION pintart_private.linked_addon(jsonb,text,text) FROM PUBLIC,anon,authenticated;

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
    or a->>'id'=sid or not (coalesce(s->'allowedAddons','[]'::jsonb) ? (a->>'id'))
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


CREATE OR REPLACE FUNCTION pintart_private.catalog_addon_config(p jsonb,sid text,d date)
RETURNS jsonb LANGUAGE sql STABLE SET search_path TO '' AS $fn$
 SELECT jsonb_build_object('subcategory',coalesce(s->>'subcat',''),'addon_only',s->'addonOnly'='true'::jsonb,
 'maintenance_days',coalesce((s->>'maintenance')::int,0),'maximum_days',coalesce((s->>'max')::int,0),'reminder',left(coalesce(s->>'addonReminder',''),500),
 'addons',coalesce((select jsonb_agg(jsonb_build_object('id',a->>'id','name',a->>'name',
 'price',case when s#>array['addonRates',a->>'id'] is not null then (a->>'price')::numeric else coalesce((select (r->>'price')::numeric from jsonb_array_elements(p->'revisions') r where r->>'service'=a->>'id' and (r->>'date')::date<=d order by r->>'date' desc limit 1),(a->>'price')::numeric) end,
 'duration',(a->>'duration')::int,'max_qty',coalesce((a->>'addonMax')::int,1),'application_kind',a->>'applicationKind','rule',a->>'rule') order by a->>'name')
 from jsonb_array_elements_text(coalesce(s->'allowedAddons','[]'::jsonb)) aid cross join lateral pintart_private.linked_addon(p,sid,aid) a WHERE a is not null),'[]'::jsonb))
 FROM pintart_private.service_item(p,sid) s
$fn$;
CREATE OR REPLACE FUNCTION pintart_private.is_repair_addon(a jsonb)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path TO '' AS $fn$
 SELECT coalesce(a->>'applicationKind'='repair',false) OR (a->>'applicationKind' is null AND coalesce(a->>'name','')~*'(repar|reposi|quebrad|canto|descolad|ro[ií]d)')
$fn$;
REVOKE ALL ON FUNCTION pintart_private.is_repair_addon(jsonb) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION pintart_private.inspiration_links(g jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path TO '' AS $fn$
 SELECT case when jsonb_typeof(g->'inspirationLinks')='array' then g->'inspirationLinks' when nullif(g->>'serviceId','') is not null then jsonb_build_array(jsonb_build_object('serviceId',g->>'serviceId','addons',coalesce(g->'inspirationAddons','[]'::jsonb))) else '[]'::jsonb end
$fn$;
REVOKE ALL ON FUNCTION pintart_private.inspiration_links(jsonb) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION pintart_private.validate_release_config(p jsonb,prior jsonb)
RETURNS void LANGUAGE plpgsql STABLE SET search_path TO '' AS $fn$
DECLARE s jsonb; c jsonb; g jsonb; old_g jsonb; l jsonb; a jsonb; k text; x jsonb; total int;
BEGIN
 FOR c IN SELECT value FROM jsonb_array_elements(p->'clients') WHERE value ? 'cancelNoticeHours' LOOP
 IF jsonb_typeof(c->'cancelNoticeHours')<>'number' OR (c->>'cancelNoticeHours')::numeric NOT BETWEEN 0 AND 8760 OR (c->>'cancelNoticeHours')::numeric<>trunc((c->>'cancelNoticeHours')::numeric) THEN RAISE EXCEPTION 'Prazo de cancelamento inválido.' USING errcode='23514'; END IF;
 END LOOP;
 FOR s IN SELECT value FROM jsonb_array_elements(p->'services') WHERE value ? 'addonRates' LOOP
 IF jsonb_typeof(s->'addonRates')<>'object' THEN RAISE EXCEPTION 'Configuração de adicionais inválida.' USING errcode='23514'; END IF;
 FOR k,a IN SELECT key,value FROM jsonb_each(s->'addonRates') LOOP
 IF jsonb_typeof(a)<>'object' OR length(coalesce(a->>'name','')) NOT BETWEEN 1 AND 150 OR jsonb_typeof(a->'price') IS DISTINCT FROM 'number' OR (a->>'price')::numeric<0 OR jsonb_typeof(a->'duration') IS DISTINCT FROM 'number' OR (a->>'duration')::numeric NOT BETWEEN 1 AND 1440 OR (a->>'duration')::numeric<>trunc((a->>'duration')::numeric) OR jsonb_typeof(a->'addonMax') IS DISTINCT FROM 'number' OR (a->>'addonMax')::numeric NOT BETWEEN 1 AND 20 OR (a->>'addonMax')::numeric<>trunc((a->>'addonMax')::numeric) OR coalesce(a->>'applicationKind','') NOT IN ('repair','decoration') OR jsonb_typeof(a->'active') IS DISTINCT FROM 'boolean' OR length(coalesce(a->>'rule',''))>500 THEN RAISE EXCEPTION 'Adicional individual inválido.' USING errcode='23514'; END IF;
 END LOOP;
 END LOOP;
 FOR g IN SELECT value FROM jsonb_array_elements(coalesce(p->'gallery','[]')) WHERE value ? 'inspirationLinks' LOOP
 SELECT value INTO old_g FROM jsonb_array_elements(coalesce(prior->'gallery','[]')) WHERE value->>'id'=g->>'id';
 IF old_g->'inspirationLinks' IS NOT DISTINCT FROM g->'inspirationLinks' THEN CONTINUE;END IF;
 IF jsonb_typeof(g->'inspirationLinks')<>'array' OR jsonb_array_length(g->'inspirationLinks')>100 OR g->>'galleryRole'<>'inspiration' OR (SELECT count(*) FROM jsonb_array_elements(g->'inspirationLinks'))<>(SELECT count(distinct value->>'serviceId') FROM jsonb_array_elements(g->'inspirationLinks')) THEN RAISE EXCEPTION 'Vínculos de inspiração inválidos.' USING errcode='23514';END IF;
 FOR l IN SELECT value FROM jsonb_array_elements(g->'inspirationLinks') LOOP
 s:=pintart_private.service_item(p,l->>'serviceId');
 IF s IS NULL OR s->'active' IS DISTINCT FROM 'true'::jsonb OR s->'addonOnly'='true'::jsonb OR jsonb_typeof(l->'addons') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Serviço ou adicionais indisponíveis.' USING errcode='23514';END IF;
 x:=pintart_private.booking_addon_lines(p,l->>'serviceId',(now() at time zone 'America/Sao_Paulo')::date,l->'addons');
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(x) i WHERE pintart_private.is_repair_addon(pintart_private.linked_addon(p,l->>'serviceId',i->>'id'))) THEN RAISE EXCEPTION 'Reparos não devem ser incluídos na decoração.' USING errcode='23514';END IF;
 SELECT (s->>'duration')::int+coalesce(sum((v->>'unitDuration')::int*(v->>'qty')::int),0) INTO total FROM jsonb_array_elements(x) v;
 IF total>1440 THEN RAISE EXCEPTION 'Duração excede um dia.' USING errcode='23514';END IF;
 END LOOP;
 END LOOP;
END $fn$;
REVOKE ALL ON FUNCTION pintart_private.validate_release_config(jsonb,jsonb) FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION pintart_private.require_inspiration_addons(p jsonb,args jsonb)
RETURNS void LANGUAGE plpgsql STABLE SET search_path TO '' AS $fn$
DECLARE g jsonb; l jsonb; required jsonb; requested jsonb; item jsonb; ref text:=nullif(args->>'inspiration_id',''); sid text:=args->>'service_id';
BEGIN
 IF ref IS NULL OR left(ref,7)='upload:' THEN RETURN;END IF;
 SELECT value INTO g FROM jsonb_array_elements(coalesce(p->'gallery','[]')) WHERE value->>'id'=ref AND value->'active'='true'::jsonb;
 IF g IS NULL THEN RAISE EXCEPTION 'Inspiração indisponível.' USING errcode='22023';END IF;
 SELECT value INTO l FROM jsonb_array_elements(pintart_private.inspiration_links(g)) WHERE value->>'serviceId'=sid;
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
REVOKE ALL ON FUNCTION pintart_private.require_inspiration_addons(jsonb,jsonb) FROM PUBLIC,anon,authenticated;

DO $fn$ DECLARE d text;BEGIN SELECT pg_get_functiondef('pintart_private.validate_payload(jsonb,jsonb)'::regprocedure) INTO d;
 IF strpos(d,'perform pintart_private.validate_fixed_finance(p,prior);')=0 THEN RAISE EXCEPTION 'Validator drift';END IF;
 EXECUTE replace(d,'perform pintart_private.validate_fixed_finance(p,prior);','perform pintart_private.validate_fixed_finance(p,prior); perform pintart_private.validate_release_config(p,prior);');END $fn$;

CREATE OR REPLACE FUNCTION pintart_private.customer_workspace(token text, action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s pintart_private.phone_portal_session%rowtype; c pintart_core.clients%rowtype; d pintart_private.customer_details%rowtype;
 u pintart_private.customer_inspiration_uploads%rowtype; cid text; admin boolean:=false; out jsonb; ident jsonb; proposed jsonb;
 nm text; ph text; dob date; em text; cpfval text; en text; ep text; delta numeric; why text; raw bytea; ref_kind text; sid text;
 p jsonb; v integer; vals jsonb; keyid uuid; expected numeric;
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
  update pintart_private.special_schedule_requests set status=args->>'status',reply=trim(args->>'reply'),responded_at=now() where id=(args->>'id')::uuid and status='Pendente';
  if not found then raise exception 'Pedido já respondido ou não encontrado.' using errcode='22023';end if;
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

CREATE OR REPLACE FUNCTION pintart_private.portal_inspiration(sid text, ref text, cid text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when ref is null or length(ref)>150 or cid is null or not exists(select 1 from pintart_core.services s where s.id=sid and s.active) then null
 when left(ref,7)='upload:' then (select left(u.title,150) from pintart_private.customer_inspiration_uploads u where u.id::text=substring(ref from 8) and (u.client_id=cid or u.published))
 else (select left(g.attributes->>'name',150) from pintart_core.flex_records g where g.collection='gallery' and g.row_id=ref and g.attributes->'active'='true'::jsonb
 and (case when g.attributes ? 'inspirationLinks' then exists(select 1 from jsonb_array_elements(pintart_private.inspiration_links(g.attributes)) l where l->>'serviceId'=sid) else (nullif(g.attributes->>'serviceId','') is null or g.attributes->>'serviceId'=sid) end)
 and g.attributes->>'image'~'^https://[^[:space:]]+$') end
$function$;


CREATE TABLE IF NOT EXISTS pintart_private.portal_activity (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),client_id text NOT NULL,kind text NOT NULL,title text NOT NULL,message text NOT NULL,created_at timestamptz NOT NULL DEFAULT now(),read_at timestamptz
);
ALTER TABLE pintart_private.portal_activity ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON pintart_private.portal_activity FROM PUBLIC,anon,authenticated;
CREATE INDEX IF NOT EXISTS portal_activity_client_idx ON pintart_private.portal_activity(client_id,created_at DESC);
CREATE OR REPLACE FUNCTION pintart_private.record_portal_activity()
RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $fn$
DECLARE n jsonb:=to_jsonb(NEW);o jsonb;label text;detail text;
BEGIN
 IF TG_OP='UPDATE' THEN o:=to_jsonb(OLD);IF n->>'status' IS NOT DISTINCT FROM o->>'status' AND n->>'reply' IS NOT DISTINCT FROM o->>'reply' THEN RETURN NEW;END IF;END IF;
 label:=case TG_TABLE_NAME when 'portal_requests' then 'Solicitação de agendamento' when 'portal_changes' then case when n->>'kind'='cancel' then 'Cancelamento' else 'Reagendamento' end when 'portal_waitlist' then 'Lista de espera' when 'cashback_requests' then 'Resgate de cashback' else 'Pedido de horário especial' end;
 detail:=label||': '||coalesce(n->>'status','Registrado');
 INSERT INTO pintart_private.portal_activity(client_id,kind,title,message) VALUES(n->>'client_id',TG_TABLE_NAME,label,detail);
 RETURN NEW;
END $fn$;
REVOKE ALL ON FUNCTION pintart_private.record_portal_activity() FROM PUBLIC,anon,authenticated;
DO $fn$ DECLARE t text;BEGIN FOREACH t IN ARRAY ARRAY['portal_requests','portal_changes','portal_waitlist','cashback_requests','special_schedule_requests'] LOOP EXECUTE format('CREATE TRIGGER portal_activity_event AFTER INSERT OR UPDATE ON pintart_private.%I FOR EACH ROW EXECUTE FUNCTION pintart_private.record_portal_activity()',t);END LOOP;END $fn$;
CREATE OR REPLACE FUNCTION pintart_private.appointment_activity(p jsonb,prior jsonb)
RETURNS void LANGUAGE plpgsql SET search_path TO '' AS $fn$
DECLARE a jsonb;o jsonb;label text;detail text;
BEGIN
 FOR a IN SELECT value FROM jsonb_array_elements(p->'appointments') LOOP
 SELECT value INTO o FROM jsonb_array_elements(prior->'appointments') WHERE value->>'id'=a->>'id';
 IF o IS NULL OR (o->>'status',o->>'date',o->>'time') IS DISTINCT FROM (a->>'status',a->>'date',a->>'time') THEN
 label:=case when a->>'status'='Cancelado' then 'Atendimento cancelado' when o is null then 'Novo agendamento' when o->>'date' is distinct from a->>'date' or o->>'time' is distinct from a->>'time' then 'Horário alterado' else 'Atendimento atualizado' end;
 detail:=label||' · '||to_char((a->>'date')::date,'DD/MM/YYYY')||' às '||(a->>'time')||' · '||(a->>'status');
 IF a->>'status'='Cancelado' AND pintart_private.net_pix_advance(p,a->>'id')>0 THEN detail:=detail||' · Sinal recebido: conferir devolução.';END IF;
 INSERT INTO pintart_private.portal_activity(client_id,kind,title,message) VALUES(a->>'client','appointment',label,detail);
 END IF;
 END LOOP;
END $fn$;
REVOKE ALL ON FUNCTION pintart_private.appointment_activity(jsonb,jsonb) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION pintart_private.enqueue_care(p jsonb, prior jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare a jsonb; old_a jsonb; s jsonb; c jsonb; r jsonb; kind text; due timestamptz; delay_h int; at_time timestamptz:=clock_timestamp();
begin
 perform pintart_private.appointment_activity(p,prior);
 for a in select value from jsonb_array_elements(p->'appointments') where value->>'status'='Concluído' loop
  select value into old_a from jsonb_array_elements(prior->'appointments') where value->>'id'=a->>'id';
  if old_a is null or old_a->>'status'='Concluído' then continue;end if;
  select value into c from jsonb_array_elements(p->'clients') where value->>'id'=a->>'client';
  if c->'consent' is distinct from 'true'::jsonb or coalesce(c->>'phone','') !~ '^\+55[0-9]{10,11}$' then continue;end if;
  select value into s from jsonb_array_elements(p->'services') where value->>'id'=a->>'service';
  foreach kind in array array['post_application','retention'] loop
   select value into r from jsonb_array_elements(p->'rules') where value->>'id'=case kind when 'post_application' then 'r4' else 'r5' end;
   if r->'on' is distinct from 'true'::jsonb or (kind='post_application' and s->'application' is distinct from 'true'::jsonb) then continue;end if;
   delay_h:=case when kind='retention' then 2 else coalesce((r->>'delayHours')::int,48) end;
   due:=at_time+make_interval(hours=>delay_h);
   insert into pintart_private.automation_alerts(kind,subject_id,due_on,details)
    values(kind,a->>'id',(due at time zone 'America/Sao_Paulo')::date,jsonb_build_object('due_at',due,'completed_at',at_time,'client_id',c->>'id','service_id',s->>'id','service',s->>'name','outcomes','[]'::jsonb))
    on conflict do nothing;
  end loop;
 end loop;
end $function$;


CREATE OR REPLACE FUNCTION pintart_private.cancel_notice_hours(p jsonb,cid text)
RETURNS int LANGUAGE sql STABLE SET search_path TO '' AS $fn$
 SELECT coalesce((select (j->>'cancelNoticeHours')::int from jsonb_array_elements(p->'clients') j where j->>'id'=cid),24)
$fn$;
REVOKE ALL ON FUNCTION pintart_private.cancel_notice_hours(jsonb,text) FROM PUBLIC,anon,authenticated;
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
 IF a IS NULL OR (a->>'date')::date+(a->>'time')::time <= (now() at time zone 'America/Sao_Paulo')+make_interval(hours=>pintart_private.cancel_notice_hours(prior,cid)) THEN RETURN NULL; END IF;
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
REVOKE ALL ON FUNCTION pintart_private.portal_auto_cancel(text,uuid) FROM PUBLIC,anon,authenticated;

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
      'cancel_notice_hours',pintart_private.cancel_notice_hours(p,cid),'can_cancel_direct',x->>'status' in ('Pendente','Confirmado') and (x->>'date')::date+(x->>'time')::time>(now() at time zone 'America/Sao_Paulo')+make_interval(hours=>pintart_private.cancel_notice_hours(p,cid)),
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
        'price',a0.price,'duration',a0.duration_minutes,'status',c.status,'created_at',c.created_at,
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
      q:=pintart_private.portal_quote(p,r.client_id,a.service_id,r.new_date);
      if (q->>'price')::numeric<>a.price or (q->>'duration')::integer<>a.duration_minutes or a.repair_count<>0
        or not coalesce(pintart_private.portal_change_slot(p,a.id,r.new_date,r.new_time,a.duration_minutes),false)
      then raise exception 'Novo horário, valor ou duração não é mais compatível. Recuse e trate manualmente.' using errcode='22023'; end if;
      p:=jsonb_set(p,'{appointments}',(select jsonb_agg(case when j->>'id'=a.id then j||jsonb_build_object('date',r.new_date,'time',to_char(r.new_time,'HH24:MI')) else j end order by ord) from jsonb_array_elements(p->'appointments') with ordinality as items(j,ord)));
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
    q:=pintart_private.portal_quote(p,cid,a.service_id,d);
    if (q->>'price')::numeric<>a.price or (q->>'duration')::integer<>a.duration_minutes or a.repair_count<>0
      then raise exception 'Esta alteração exige revisão de preço ou duração. Consulte o estúdio.' using errcode='22023'; end if;
    if action='change_slots' then
      select coalesce(jsonb_agg(to_char(x,'HH24:MI') order by x),'[]'::jsonb) into out_rows
      from pintart_private.work_slot_starts(p,d,a.duration_minutes) x
      where pintart_private.portal_change_slot(p,a.id,d,x::time,a.duration_minutes)
       and (d<>a.appointment_date or x::time<>a.start_time);
      return jsonb_build_object('slots',out_rows,'price',a.price,'duration',a.duration_minutes);
    end if;
    if coalesce(args->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Horário inválido.' using errcode='22023'; end if;
    t:=(args->>'time')::time;
    if (d=a.appointment_date and t=a.start_time) or not coalesce(pintart_private.portal_change_slot(p,a.id,d,t,a.duration_minutes),false)
      then raise exception 'Novo horário indisponível.' using errcode='22023'; end if;
  end if;
  if (select count(*) from pintart_private.portal_changes c where c.client_id=cid and c.status='Solicitado')>=3
    or (select count(*) from pintart_private.portal_changes c where c.client_id=cid and c.created_at>now()-interval '24 hours')>=10
    then raise exception 'Limite de solicitações atingido. Aguarde o estúdio.' using errcode='22023'; end if;
  insert into pintart_private.portal_changes(owner_uid,client_id,appointment_id,kind,old_date,old_time,new_date,new_time)
   values(uid,cid,a.id,k,a.appointment_date,a.start_time,d,t) returning * into r;
  if k='cancel' then q:=pintart_private.portal_auto_cancel(a.id,r.id);if q is not null then return q;end if;end if;
  return jsonb_build_object('id',r.id,'status',r.status,'kind',r.kind);
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_gateway(action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare cid text; result jsonb; p jsonb; d date; sid text; reqs jsonb; revised jsonb; t jsonb; alt text; sv pintart_core.services%rowtype; cl pintart_core.clients%rowtype;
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
  -- Replacement suggestion is only returned for a valid date/service, never silently changes the request.
  if action='slots' then
   select * into sv from pintart_core.services where id=sid and active;
   select * into cl from pintart_core.clients where id=cid;
   if sv.id is not null and sv.maximum_days>0 and cl.last_visit is not null and d>cl.last_visit+sv.maximum_days then
    select j->>'replace' into alt from jsonb_array_elements(p->'services') j where j->>'id'=sid;
    if alt is not null and alt<>sid and exists(select 1 from pintart_core.services where id=alt and active) then
     t:=pintart_private.portal_quote(p,cid,alt,d);
     return jsonb_build_object('replacement',jsonb_build_object('id',alt,'name',t->>'name','price',t->'price','duration',t->'duration'),'slots','[]'::jsonb);
    end if;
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

CREATE OR REPLACE FUNCTION pintart_private.relationship_customer(token text, action text, args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s pintart_private.phone_portal_session%rowtype; rid uuid; rows jsonb;
begin
 if coalesce(token,'')!~'^[a-f0-9]{64}$' then return jsonb_build_object('session_expired',true);end if;
 select * into s from pintart_private.phone_portal_session where token_hash=sha256(convert_to(token,'UTF8')) for update;
 if not found or s.expires_at<=now() or s.last_used<=now()-interval '30 minutes' or not pintart_private.phone_portal_link_ok(s.client_id,s.user_id,s.revision,s.identity_hash) then return jsonb_build_object('session_expired',true);end if;
 update pintart_private.phone_portal_session set last_used=now() where token_hash=s.token_hash;
 if action='read' then
  rid:=(args->>'id')::uuid;
  update pintart_private.portal_activity set read_at=coalesce(read_at,now()) where id=rid and client_id=s.client_id;
  update pintart_private.relationship_notices n set read_at=coalesce(n.read_at,now()) where n.id=rid and n.client_id=s.client_id and pintart_private.relationship_notice_valid(n);
 elsif action='read_all' then
  update pintart_private.portal_activity set read_at=coalesce(read_at,now()) where client_id=s.client_id and read_at is null;
  update pintart_private.relationship_notices n set read_at=coalesce(n.read_at,now()) where n.client_id=s.client_id and n.read_at is null and pintart_private.relationship_notice_valid(n);
 elsif action is distinct from 'list' then raise exception 'Operação inválida.' using errcode='22023';end if;
 select coalesce(jsonb_agg(x order by (x->>'created_at')::timestamptz desc),'[]'::jsonb) into rows
 from (select jsonb_build_object('id',n.id,'kind',n.kind,'created_at',n.created_at,'expires_at',n.expires_at,'read_at',n.read_at)||pintart_private.relationship_message(n) x
 from pintart_private.relationship_notices n where n.client_id=s.client_id and pintart_private.relationship_notice_valid(n)
 order by n.created_at desc limit 100) q;
 select coalesce(jsonb_agg(x order by x->>'created_at' desc),'[]'::jsonb) into rows from (select value x from jsonb_array_elements(rows) union all select jsonb_build_object('id',e.id,'kind',e.kind,'title',e.title,'message',e.message,'tab','booking','created_at',e.created_at,'read_at',e.read_at) from pintart_private.portal_activity e where e.client_id=s.client_id order by 1 limit 250) z;
 return jsonb_build_object('rows',rows,'unread',(select count(*) from pintart_private.relationship_notices n where n.client_id=s.client_id and n.read_at is null and pintart_private.relationship_notice_valid(n))+(select count(*) from pintart_private.portal_activity e where e.client_id=s.client_id and e.read_at is null));
end $function$;
-- Synthetic, read-only assertions. No real data is used or mutated.
DO $verify$
DECLARE p jsonb:='{"clients":[{"id":"test24"},{"id":"test72","cancelNoticeHours":72}],"services":[{"id":"a","name":"Alongamento","active":true,"price":150,"duration":90,"allowedAddons":["chrome"],"addonRates":{"chrome":{"name":"Pó cromado","price":25,"duration":15,"addonMax":1,"active":true,"applicationKind":"decoration"}}},{"id":"b","name":"Blindagem","active":true,"price":110,"duration":60,"allowedAddons":["chrome"],"addonRates":{"chrome":{"name":"Pó cromado","price":12,"duration":4,"addonMax":1,"active":true,"applicationKind":"decoration"}}},{"id":"chrome","name":"Pó cromado","active":true,"addonOnly":true,"price":20,"duration":10,"addonMax":1}],"revisions":[],"gallery":[{"id":"photo","active":true,"galleryRole":"inspiration","inspirationLinks":[{"serviceId":"a","addons":[{"id":"chrome","qty":1}]},{"serviceId":"b","addons":[]}]}]}'::jsonb;
a jsonb;b jsonb;
BEGIN
 a:=pintart_private.booking_addon_lines(p,'a','2027-01-22','[{"id":"chrome","qty":1}]');
 b:=pintart_private.booking_addon_lines(p,'b','2027-01-22','[{"id":"chrome","qty":1}]');
 IF (a->0->>'unitPrice')::numeric<>25 OR (a->0->>'unitDuration')::int<>15 OR (b->0->>'unitPrice')::numeric<>12 OR (b->0->>'unitDuration')::int<>4 THEN RAISE EXCEPTION 'Falha nos preços e durações individuais.';END IF;
 IF (pintart_private.catalog_addon_config(p,'a','2027-01-22')#>>'{addons,0,price}')::numeric IS DISTINCT FROM 25::numeric THEN RAISE EXCEPTION 'Falha na projeção de preço.';END IF;
 IF pintart_private.cancel_notice_hours(p,'test24')<>24 OR pintart_private.cancel_notice_hours(p,'test72')<>72 THEN RAISE EXCEPTION 'Falha na política de cancelamento.';END IF;
 PERFORM pintart_private.validate_release_config(p,'{"gallery":[]}'::jsonb);
 PERFORM pintart_private.require_inspiration_addons(p,'{"inspiration_id":"photo","service_id":"a","date":"2027-01-22","addons":[{"id":"chrome","qty":1}]}');
 BEGIN PERFORM pintart_private.require_inspiration_addons(p,'{"inspiration_id":"photo","service_id":"a","date":"2027-01-22","addons":[]}');RAISE EXCEPTION 'Composição incompleta não foi rejeitada';EXCEPTION WHEN SQLSTATE '22023' THEN NULL;END;
 BEGIN PERFORM pintart_private.require_inspiration_addons(p,'{"inspiration_id":"photo","service_id":"b","date":"2027-01-22","addons":[{"id":"chrome","qty":1}]}');RAISE EXCEPTION 'Decoração extra não foi rejeitada';EXCEPTION WHEN SQLSTATE '22023' THEN NULL;END;
END $verify$;
-- Copy the initial values of shared add-on links into individual service records.
-- No data is deleted and no prices already configured by Raquel are overwritten.
-- Fail atomically if any future add-on revisions exist or reconstruction differs.
DO $backfill$
DECLARE prior jsonb;p jsonb;v integer;new_services jsonb;old_services jsonb;
BEGIN
 PERFORM 1 FROM pintart_private.state_head WHERE id=1 FOR UPDATE;
 SELECT payload,version INTO STRICT prior,v FROM public.pintart_state WHERE id=1;
 IF NOT pintart_core.snapshot_integrity() OR (SELECT source_version FROM pintart_core.sync_cursor WHERE id=1) IS DISTINCT FROM v THEN RAISE EXCEPTION 'Agenda inconsistente';END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(prior->'revisions') r JOIN LATERAL jsonb_array_elements(prior->'services') a ON a->>'id'=r->>'service' WHERE a->'addonOnly'='true'::jsonb) THEN RAISE EXCEPTION 'Existe reajuste de adicional: revisar antes de individualizar';END IF;
 SELECT jsonb_agg(CASE WHEN jsonb_array_length(coalesce(s->'allowedAddons','[]'))>0 THEN s||jsonb_build_object('addonRates',coalesce((SELECT jsonb_object_agg(a->>'id',jsonb_build_object('name',a->>'name','price',(a->>'price')::numeric,'duration',(a->>'duration')::int,'addonMax',coalesce((a->>'addonMax')::int,1),'active',true,'applicationKind',case when pintart_private.is_repair_addon(a) then 'repair' else 'decoration' end,'rule','')) FROM jsonb_array_elements(prior->'services') a WHERE a->'addonOnly'='true'::jsonb AND coalesce(s->'allowedAddons','[]')?(a->>'id')),'{}'::jsonb)||coalesce(s->'addonRates','{}'::jsonb)) ELSE s END ORDER BY ord) INTO new_services FROM jsonb_array_elements(prior->'services') WITH ORDINALITY t(s,ord);
 p:=jsonb_set(prior,'{services}',new_services);
 IF p=prior THEN RETURN; END IF;
 PERFORM pintart_private.validate_payload(p,prior);
 IF (p-'services') IS DISTINCT FROM (prior-'services') THEN RAISE EXCEPTION 'Alteração inesperada nos dados';END IF;
 -- Check every pre-existing service attribute; only the new per-link map changes.
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(prior->'services') o JOIN jsonb_array_elements(p->'services') n ON n->>'id'=o->>'id' WHERE (o-'addonRates') IS DISTINCT FROM (n-'addonRates')) OR jsonb_array_length(prior->'services')<>jsonb_array_length(p->'services') THEN RAISE EXCEPTION 'Alteração inesperada de serviço'; END IF;
 INSERT INTO pintart_private.state_backup(id,version,payload,original_updated_at,original_updated_by,captured_at) SELECT 1,v,prior,updated_at,updated_by,now() FROM pintart_private.state_head WHERE id=1 ON CONFLICT(id) DO UPDATE SET version=excluded.version,payload=excluded.payload,original_updated_at=excluded.original_updated_at,original_updated_by=excluded.original_updated_by,captured_at=excluded.captured_at;
 PERFORM pintart_core.sync_state(p,v+1);
 PERFORM pintart_core.sync_document_metadata(p);
 IF NOT pintart_core.snapshot_integrity() OR pintart_core.reconstruct_state() IS DISTINCT FROM p THEN RAISE EXCEPTION 'Reconstrução relacional inconsistente';END IF;
 UPDATE pintart_private.state_head SET version=v+1,updated_at=now() WHERE id=1 AND version=v;
 IF NOT FOUND THEN RAISE EXCEPTION 'Alteração concorrente';END IF;
 INSERT INTO pintart_private.audit(version,actor) VALUES(v+1,NULL);
END $backfill$;

COMMIT;
