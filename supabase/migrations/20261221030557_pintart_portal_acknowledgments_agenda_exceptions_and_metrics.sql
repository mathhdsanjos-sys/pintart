-- Harmonize the public passwordless RPCs with the existing private-schema pattern.
-- No changes to phone/DOB credentials, throttling, sessions or the admin MFA window.
alter function public.pintart_phone_login(text,text) set schema pintart_private;
alter function public.pintart_phone_portal(text,text,jsonb) set schema pintart_private;
create function public.pintart_phone_login(phone text,birth text) returns jsonb
language sql security invoker set search_path='' return pintart_private.pintart_phone_login(phone,birth);
create function public.pintart_phone_portal(token text,action text,args jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' return pintart_private.pintart_phone_portal(token,action,args);
revoke all on function public.pintart_phone_login(text,text),public.pintart_phone_portal(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.pintart_phone_login(text,text),public.pintart_phone_portal(text,text,jsonb) to anon;
-- Date-specific overrides take precedence over weekly hours; existing visits are preserved.

CREATE OR REPLACE FUNCTION pintart_private.working_hours(cfg jsonb, d date)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare h jsonb; days_text text; wd text;
begin
 if d is null then return null;end if;
 select q.value into h from jsonb_array_elements(coalesce(cfg->'agendaExceptions','[]'::jsonb)) q(value) where q.value->>'date'=d::text limit 1;
 if h is not null then
  if h->'enabled'='true'::jsonb then return jsonb_build_object('start',h->>'start','end',h->>'end');end if;
  return null;
 end if;
 if cfg ? 'weeklyHours' then
  h:=cfg->'weeklyHours'->(extract(dow from d)::integer::text);
  if h->'enabled'='true'::jsonb then return jsonb_build_object('start',h->>'start','end',h->>'end');end if;
  return null;
 end if;
 days_text:=translate(lower(coalesce(cfg->>'days','segunda, quarta e quinta')), 'áàãâéêíóôõúç','aaaaeeiooouc');
 days_text:=regexp_replace(regexp_replace(days_text,'-feira','','g'),'\s+e\s+',',','g');
 wd:=(array['domingo','segunda','terca','quarta','quinta','sexta','sabado'])[extract(dow from d)::integer+1];
 if days_text !~ '^\s*(domingo|segunda|terca|quarta|quinta|sexta|sabado)(\s*,\s*(domingo|segunda|terca|quarta|quinta|sexta|sabado))*\s*$'
   or not exists(select 1 from unnest(string_to_array(days_text,',')) x where trim(x)=wd) then return null;end if;
 return jsonb_build_object('start',coalesce(cfg->>'start','09:00'),'end',coalesce(cfg->>'end','18:00'));
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.validate_schedule_extensions(p jsonb, prior jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare cfg jsonb:=p->'settings'; wh jsonb:=cfg->'weeklyHours'; b jsonb; h jsonb; a jsonb; ix integer; old_a jsonb; start_at time; end_at time;
begin
 if cfg ? 'agendaExceptions' then
  if jsonb_typeof(cfg->'agendaExceptions') is distinct from 'array' or jsonb_array_length(cfg->'agendaExceptions')>1000 then raise exception 'Exceções de agenda inválidas.' using errcode='23514';end if;
  for h in select value from jsonb_array_elements(cfg->'agendaExceptions') loop
   if jsonb_typeof(h) is distinct from 'object' or not coalesce(pintart_private.valid_date(h->>'date'),false)
    or jsonb_typeof(h->'enabled') is distinct from 'boolean' or coalesce(h->>'start','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    or coalesce(h->>'end','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or h->>'start'>=h->>'end' then raise exception 'Horário excepcional inválido.' using errcode='23514';end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(cfg->'agendaExceptions') x group by x->>'date' having count(*)>1) then raise exception 'Data excepcional duplicada.' using errcode='23514';end if;
 end if;
 if cfg ? 'portalTermTopics' then
  if jsonb_typeof(cfg->'portalTermTopics') is distinct from 'array' or jsonb_array_length(cfg->'portalTermTopics')>20 then raise exception 'Limite de 20 tópicos do termo.' using errcode='23514';end if;
  if exists(select 1 from jsonb_array_elements(cfg->'portalTermTopics') x where jsonb_typeof(x)<>'string' or length(trim(x#>>'{}')) not between 3 and 1000) then raise exception 'Tópico do termo inválido.' using errcode='23514';end if;
 end if;
 if cfg ? 'weeklyHours' then
  if jsonb_typeof(wh) is distinct from 'object' or (select count(*) from jsonb_object_keys(wh))<>7 then raise exception 'Configure os sete dias da semana.' using errcode='23514';end if;
  for ix in 0..6 loop
   h:=wh->(ix::text);
   if jsonb_typeof(h) is distinct from 'object' or jsonb_typeof(h->'enabled') is distinct from 'boolean'
    or coalesce(h->>'start','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or coalesce(h->>'end','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    or h->>'start'>=h->>'end' then raise exception 'Horário semanal inválido.' using errcode='23514';end if;
  end loop;
  -- Only enforce new/moved reservations; changing opening hours preserves
  -- already reserved visits and their audit/history.
  for a in select value from jsonb_array_elements(p->'appointments') where value->>'status' in ('Pendente','Confirmado') loop
   select value into old_a from jsonb_array_elements(prior->'appointments') where value->>'id'=a->>'id';
   if old_a is not null and old_a->>'status' in ('Pendente','Confirmado') and (a->>'date',a->>'time',a->>'duration') is not distinct from (old_a->>'date',old_a->>'time',old_a->>'duration') then continue;end if;
   start_at:=pintart_private.day_start(p,(a->>'date')::date);end_at:=pintart_private.day_end(p,(a->>'date')::date);
   if start_at is null or (a->>'time')::time<start_at or (a->>'date')::date+(a->>'time')::time+(a->>'duration')::int*interval '1 minute'>(a->>'date')::date+end_at then
    raise exception 'Agendamento fora do horário personalizado do dia.' using errcode='23514';end if;
  end loop;
 end if;
 -- A date-specific override is enforced even for a legacy weekly schedule.
 if cfg ? 'agendaExceptions' and not (cfg ? 'weeklyHours') then
  for a in select ap.value from jsonb_array_elements(p->'appointments') ap(value) where ap.value->>'status' in ('Pendente','Confirmado') and exists(select 1 from jsonb_array_elements(cfg->'agendaExceptions') x where x->>'date'=ap.value->>'date') loop
   select value into old_a from jsonb_array_elements(prior->'appointments') where value->>'id'=a->>'id';
   if old_a is not null and old_a->>'status' in ('Pendente','Confirmado') and (a->>'date',a->>'time',a->>'duration') is not distinct from (old_a->>'date',old_a->>'time',old_a->>'duration') then continue;end if;
   start_at:=pintart_private.day_start(p,(a->>'date')::date);end_at:=pintart_private.day_end(p,(a->>'date')::date);
   if start_at is null or (a->>'time')::time<start_at or (a->>'date')::date+(a->>'time')::time+(a->>'duration')::int*interval '1 minute'>(a->>'date')::date+end_at then raise exception 'Agendamento fora do horário excepcional.' using errcode='23514';end if;
  end loop;
 end if;
 if cfg ? 'agendaBlocks' and (jsonb_typeof(cfg->'agendaBlocks') is distinct from 'array' or jsonb_array_length(cfg->'agendaBlocks')>3000) then raise exception 'Bloqueios pessoais inválidos.' using errcode='23514';end if;
 for b in select value from jsonb_array_elements(coalesce(cfg->'agendaBlocks','[]'::jsonb)) loop
  if jsonb_typeof(b) is distinct from 'object' or coalesce(b->>'id','') !~ '^[a-zA-Z0-9_-]{1,128}$' or not coalesce(pintart_private.valid_date(b->>'date'),false)
   or length(trim(coalesce(b->>'title',''))) not between 1 and 150 or length(coalesce(b->>'notes',''))>500
   or coalesce(b->>'start','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or coalesce(b->>'end','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or b->>'start'>=b->>'end' then raise exception 'Compromisso pessoal inválido.' using errcode='23514';end if;
 end loop;
 if exists(select 1 from jsonb_array_elements(coalesce(cfg->'agendaBlocks','[]'::jsonb)) x group by x->>'id' having count(*)>1) then raise exception 'Bloqueio duplicado.' using errcode='23514';end if;
 if exists(select 1 from jsonb_array_elements(coalesce(cfg->'agendaBlocks','[]'::jsonb)) bb join jsonb_array_elements(coalesce(cfg->'agendaBlocks','[]'::jsonb)) cc
  on bb->>'id'<cc->>'id' and bb->>'date'=cc->>'date' and bb->>'start'<cc->>'end' and bb->>'end'>cc->>'start') then raise exception 'Conflito entre bloqueios pessoais.' using errcode='23514';end if;
 if exists(select 1 from jsonb_array_elements(p->'appointments') aa where aa->>'status' in ('Pendente','Confirmado','Concluído')
  and pintart_private.slot_is_blocked(p,(aa->>'date')::date,(aa->>'time')::time,(aa->>'duration')::int)) then raise exception 'Compromisso pessoal conflita com atendimento reservado.' using errcode='23514';end if;
end $function$;

-- Versioned acknowledgements contain the exact customer-facing text at acceptance.
create table pintart_private.portal_acknowledgments (
 id uuid primary key default gen_random_uuid(),
 client_id text not null references pintart_core.clients(id) on delete restrict,
 kind text not null check(kind in ('term','notice','price')),
 subject_id text not null,
 version text not null check(version ~ '^[a-f0-9]{64}$'),
 content jsonb not null,
 accepted_at timestamptz not null default now(),
 unique(client_id,kind,subject_id,version)
);
alter table pintart_private.portal_acknowledgments enable row level security;
revoke all on pintart_private.portal_acknowledgments from public,anon,authenticated,service_role;
create index portal_ack_client_idx on pintart_private.portal_acknowledgments(client_id,accepted_at desc);

create function pintart_private.portal_term_items() returns jsonb
language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',n::text,'kind','term','text',t#>>'{}',
 'version',encode(sha256(convert_to(jsonb_build_array(n,t)::text,'UTF8')),'hex')) order by n),'[]'::jsonb)
 from jsonb_array_elements(coalesce((select value from pintart_core.document_properties where section='settings' and property='portalTermTopics'),'[]'::jsonb)) with ordinality v(t,n)
$$;
create function public.pintart_public_terms() returns jsonb
language sql stable security invoker set search_path='' return pintart_private.portal_term_items();
revoke all on function pintart_private.portal_term_items(),public.pintart_public_terms() from public,anon,authenticated;
grant execute on function pintart_private.portal_term_items(),public.pintart_public_terms() to anon,authenticated;

create function pintart_private.portal_requirements(cid text) returns jsonb
language sql stable set search_path='' as $$
 with items as (
 select j as item from jsonb_array_elements(pintart_private.portal_term_items()) j
 union all
 select jsonb_build_object('id',m.row_id,'kind','notice','title',left(m.attributes->>'name',150),'text',left(m.attributes->>'text',4000),
  'version',encode(sha256(convert_to(jsonb_build_array(m.row_id,m.attributes->'name',m.attributes->'text',m.attributes->'start',m.attributes->'end')::text,'UTF8')),'hex'))
 from pintart_core.flex_records m where m.collection='notices' and m.attributes->'active'='true'::jsonb
 and m.attributes->'mandatory'='true'::jsonb
 and m.attributes->>'start'<=(now() at time zone 'America/Sao_Paulo')::date::text and m.attributes->>'end'>=(now() at time zone 'America/Sao_Paulo')::date::text
 )
 select coalesce(jsonb_agg(item order by item->>'kind' desc,item->>'id'),'[]'::jsonb) from items
 where not exists(select 1 from pintart_private.portal_acknowledgments a where a.client_id=cid and a.kind=item->>'kind' and a.subject_id=item->>'id' and a.version=item->>'version')
$$;
create function pintart_private.portal_accept_items(cid text,expected jsonb,accepted jsonb) returns void
language plpgsql set search_path='' as $$
declare i jsonb;
begin
 if jsonb_typeof(accepted) is distinct from 'array' or jsonb_array_length(accepted)<>jsonb_array_length(expected)
 or exists(select 1 from jsonb_array_elements(expected) x where not accepted @> jsonb_build_array(jsonb_build_object('kind',x->>'kind','id',x->>'id','version',x->>'version'))) then
  raise exception 'Confirme cada tópico e aviso atualizado.' using errcode='22023';end if;
 for i in select value from jsonb_array_elements(expected) loop
  insert into pintart_private.portal_acknowledgments(client_id,kind,subject_id,version,content)
  values(cid,i->>'kind',i->>'id',i->>'version',i) on conflict(client_id,kind,subject_id,version) do nothing;
 end loop;
end $$;

create function pintart_private.portal_price_item(sid text,d date) returns jsonb
language sql stable set search_path='' as $$
 select jsonb_build_object('kind','price','id',r.id,'version',encode(sha256(convert_to(jsonb_build_array(r.id,r.effective_date,r.price)::text,'UTF8')),'hex'),
 'date',r.effective_date,'price',r.price,'service',s.name)
 from pintart_core.price_revisions r join pintart_core.services s on s.id=r.service_id where r.service_id=sid and r.effective_date<=d
 and r.effective_date>(now() at time zone 'America/Sao_Paulo')::date
 order by r.effective_date desc limit 1
$$;

CREATE OR REPLACE FUNCTION pintart_private.phone_signup(args jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare ph text; dob date; nm text; em text; phash bytea; cid text; p jsonb; prior jsonb; h pintart_private.state_head%rowtype;
 terms jsonb; generic jsonb:=jsonb_build_object('ok',false,'message','Não foi possível criar o cadastro. Se já possui cadastro, use Entrar; caso contrário, confira os dados ou fale com o estúdio.');
begin
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>3000 then return generic;end if;
 ph:=pintart_private.phone_login_normalize(args->>'phone');
 phash:=pintart_private.phone_login_digest(coalesce(ph,'invalid-signup'));
 -- Bound storage and abuse from unauthenticated signup. Separate from login attempts.
 perform pg_advisory_xact_lock(hashtextextended('pintart_phone_signup',0));
 delete from pintart_private.phone_signup_attempt where created_at<now()-interval '24 hours';
 if (select count(*) from pintart_private.phone_signup_attempt where created_at>now()-interval '1 hour')>=30
 or (select count(*) from pintart_private.phone_signup_attempt where phone_hash=phash and created_at>now()-interval '1 hour')>=3
 or (select count(*) from pintart_private.phone_signup_attempt where phone_hash=phash)>=8 then return generic;end if;
 insert into pintart_private.phone_signup_attempt(phone_hash) values(phash);
 nm:=trim(regexp_replace(coalesce(args->>'name',''),'[[:space:]]+',' ','g'));
 em:=lower(trim(coalesce(args->>'email','')));
 if ph is null or char_length(nm) not between 3 and 120 or nm!~ '[[:alpha:]]' or coalesce(args->>'birth','')!~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
 or (em<>'' and (char_length(em)>254 or em !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' or em like '%.invalid'))
 or args->'accept' is distinct from 'true'::jsonb then return generic;end if;
 begin dob:=(args->>'birth')::date;exception when datetime_field_overflow or invalid_datetime_format then return generic;end;
 if dob<date '1900-01-01' or dob>(now() at time zone 'America/Sao_Paulo')::date then return generic;end if;
 select * into strict h from pintart_private.state_head where id=1 for update;
 terms:=pintart_private.portal_term_items();
 if jsonb_array_length(terms)>0 and (jsonb_typeof(args->'terms') is distinct from 'array' or jsonb_array_length(args->'terms')<>jsonb_array_length(terms)
 or exists(select 1 from jsonb_array_elements(terms) x where not args->'terms' @> jsonb_build_array(jsonb_build_object('kind',x->>'kind','id',x->>'id','version',x->>'version')))) then return generic;end if;
 if exists(select 1 from pintart_core.clients c where pintart_private.phone_login_normalize(c.phone)=ph or (em<>'' and c.email=em) or (c.birth_date=dob and lower(trim(regexp_replace(c.name,'[[:space:]]+',' ','g')))=lower(nm))) then return generic;end if;
 prior:=pintart_core.reconstruct_state();
 if not pintart_core.snapshot_integrity() or (select source_version from pintart_core.sync_cursor where id=1) is distinct from h.version then raise exception 'Dados indisponíveis. Consulte o estúdio.' using errcode='23514';end if;
 cid:=gen_random_uuid()::text;
 if em='' then em:='portal-'||cid||'@pintart.invalid';end if;
 p:=jsonb_set(prior,'{clients}',(prior->'clients')||jsonb_build_array(jsonb_build_object(
 'id',cid,'name',nm,'phone',ph,'birth',dob::text,'email',em,'last','','cashback',0,'noshow',0,'notes','','consent',false,
 'emailNotifications',false,'maintenanceEmailConsent',false,'signupSource','portal','registeredAt',now())));
 perform pintart_private.validate_payload(p,prior);
 perform pintart_private.validate_finance_transition(p,prior);
 perform pintart_private.validate_fiscal(p);
 perform pintart_private.validate_directory(p,prior);
 perform pintart_private.validate_stock_packages(p,prior);
 -- Only an appended client; administrative financial transitions are unchanged.
 insert into pintart_private.state_backup(id,version,payload,original_updated_at,original_updated_by,captured_at)
 values(1,h.version,prior,h.updated_at,h.updated_by,now()) on conflict(id) do update set version=excluded.version,payload=excluded.payload,original_updated_at=excluded.original_updated_at,original_updated_by=excluded.original_updated_by,captured_at=excluded.captured_at;
 perform pintart_core.sync_state(p,h.version+1);
 -- PIX projection is unchanged: the ledger was not touched.
 perform pintart_core.sync_document_metadata(p);
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from p then raise exception 'Falha de integridade.' using errcode='23514';end if;
 update pintart_private.state_head set version=h.version+1,updated_at=now(),updated_by=null where id=1;
 insert into pintart_private.audit(version,actor) values(h.version+1,null);
 insert into pintart_private.phone_identities(client_id) values(cid);
 if jsonb_array_length(terms)>0 then perform pintart_private.portal_accept_items(cid,terms,args->'terms');end if;
 return jsonb_build_object('ok',true);
exception when unique_violation then return generic;
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.portal_content()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare cfg jsonb; content jsonb; today text:=(now() at time zone 'America/Sao_Paulo')::date::text;
begin
 if pintart_private.portal_identity() is null then raise exception 'Acesso negado.' using errcode='42501';end if;
 select coalesce(jsonb_object_agg(property,value),'{}'::jsonb) into cfg from pintart_core.document_properties where section='settings';
 content:=jsonb_build_object(
 'studio',left(coalesce(cfg->>'studio','Pintart'),150),
 'professional',left(coalesce(cfg->>'professional',''),150),
 'email',left(coalesce(cfg->>'email',''),254),
 'phone',left(coalesce(cfg->>'phone',''),30),
 'title',left(coalesce(cfg->>'portalTitle','Seu tempo, seu cuidado.'),150),
 'subtitle',left(coalesce(cfg->>'portalSubtitle','Escolha seu cuidado e acompanhe suas visitas ao estúdio.'),600),
 'about',left(coalesce(cfg->>'portalAbout',''),4000),
 'address',left(coalesce(cfg->>'portalAddress',''),600),
 'additional',left(coalesce(cfg->>'portalAdditional',''),4000),
 'days',left(coalesce(cfg->>'days',''),180),
 'start',left(coalesce(cfg->>'start',''),5),
 'end',left(coalesce(cfg->>'end',''),5),
 'weekly_hours',case when jsonb_typeof(cfg->'weeklyHours')='object' then (select jsonb_object_agg(k,jsonb_build_object('enabled',v->'enabled','start',v->>'start','end',v->>'end')) from jsonb_each(cfg->'weeklyHours') q(k,v) where k in ('0','1','2','3','4','5','6')) else null end,
 'pix',case when cfg->'portalShowPix' is distinct from 'false'::jsonb then left(coalesce(cfg->>'pix',''),254) else '' end,
 'pix_name',case when cfg->'portalShowPix' is distinct from 'false'::jsonb and coalesce(cfg->>'pix','')<>'' then left(coalesce(cfg->>'pixName',''),100) else '' end,
 'rules',left(coalesce(cfg->>'portalRules',''),12000),
 'logo',case when cfg->>'portalLogo' ~ '^https://[^[:space:]]+$' then left(cfg->>'portalLogo',2000) else '' end,
 'cover',case when cfg->>'portalCover' ~ '^https://[^[:space:]]+$' then left(cfg->>'portalCover',2000) else '' end,
 'notices',coalesce((select jsonb_agg(jsonb_build_object('name',left(attributes->>'name',150),'text',left(attributes->>'text',4000)) order by ordinal) from
 (select attributes,ordinal from pintart_core.flex_records where collection='notices' and attributes->'active'='true'::jsonb and attributes->'mandatory' is distinct from 'true'::jsonb
 and attributes->>'start'<=today and attributes->>'end'>=today order by ordinal limit 30) n),'[]'::jsonb),
 'requirements',pintart_private.portal_requirements(pintart_private.portal_identity()),
 'media',coalesce((select jsonb_agg(jsonb_build_object('id',row_id,'type',collection,'title',left(attributes->>'name',150),'description',left(attributes->>'desc',2000),'category',left(attributes->>'cat',60),
 'image',case when attributes->>'image' ~ '^https://[^[:space:]]+$' then left(attributes->>'image',2000) else '' end,
 'url',case when collection<>'gallery' and attributes->>'url' ~ '^https://[^[:space:]]+$' then left(attributes->>'url',2000) else '' end)
 order by collection,ordinal) from (select collection,row_id,attributes,ordinal from pintart_core.flex_records where collection in ('gallery','products','courses') and (collection<>'products' or cfg->'shop'='true'::jsonb)
 and attributes->'active'='true'::jsonb order by collection,ordinal limit 100) m),'[]'::jsonb));
 return content;
end $function$;

-- Daily per-client deduplication; published products only; no user data in metrics.
create table pintart_private.portal_product_events(
 id uuid primary key default gen_random_uuid(),
 client_id text not null references pintart_core.clients(id) on delete restrict,
 product_id text not null,
 product_name text not null,
 category text not null,
 event_kind text not null check(event_kind in ('view','click')),
 occurred_on date not null,
 origin text not null check(origin in ('direct','instagram','whatsapp','other')),
 created_at timestamptz not null default now(),
 unique(client_id,product_id,event_kind,occurred_on)
);
alter table pintart_private.portal_product_events enable row level security;
revoke all on table pintart_private.portal_product_events from public,anon,authenticated,service_role;
create index portal_product_event_day on pintart_private.portal_product_events(occurred_on,product_id);
create function pintart_private.portal_record_product(cid text,args jsonb) returns jsonb
language plpgsql set search_path='' as $$
declare item jsonb; k text:=args->>'event'; orig text:=coalesce(args->>'origin','direct');
begin
 if cid is null then raise exception 'Acesso negado.' using errcode='42501';end if;
 if k is null or k not in ('view','click') or orig not in ('direct','instagram','whatsapp','other') then raise exception 'Evento inválido.' using errcode='22023';end if;
 if (select value from pintart_core.document_properties where section='settings' and property='shop') is distinct from 'true'::jsonb then return jsonb_build_object('ok',false);end if;
 select attributes into item from pintart_core.flex_records where collection='products' and row_id=args->>'product_id' and attributes->'active'='true'::jsonb;
 if item is null then return jsonb_build_object('ok',false);end if;
 insert into pintart_private.portal_product_events(client_id,product_id,product_name,category,event_kind,occurred_on,origin)
 values(cid,args->>'product_id',left(coalesce(item->>'name','Produto'),150),left(coalesce(item->>'cat','Outros'),60),k,(now() at time zone 'America/Sao_Paulo')::date,orig)
 on conflict(client_id,product_id,event_kind,occurred_on) do nothing;
 return jsonb_build_object('ok',true);
end $$;
create function pintart_private.portal_product_report(args jsonb) returns jsonb
language plpgsql stable set search_path='' as $$
declare d1 date; d2 date;
begin
 if auth.uid() is null or not pintart_private.is_admin() or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Segundo fator administrativo obrigatório.' using errcode='42501';end if;
 d1:=(args->>'from')::date;d2:=(args->>'to')::date;
 if d1 is null or d2 is null or d2<d1 or d2-d1>366 then raise exception 'Informe um período de até 367 dias.' using errcode='22023';end if;
 return jsonb_build_object('from',d1,'to',d2,
 'products',coalesce((select jsonb_agg(to_jsonb(q) order by q.clicks desc,q.views desc,q.name) from
 (select ev.product_id id,max(ev.product_name) name,max(ev.category) category,count(*) filter(where ev.event_kind='view') views,count(*) filter(where ev.event_kind='click') clicks
 from pintart_private.portal_product_events ev where occurred_on between d1 and d2 group by ev.product_id) q),'[]'::jsonb),
 'categories',coalesce((select jsonb_agg(to_jsonb(q) order by q.clicks desc,q.views desc,q.category) from
 (select category,count(*) filter(where event_kind='view') views,count(*) filter(where event_kind='click') clicks from pintart_private.portal_product_events where occurred_on between d1 and d2 group by category) q),'[]'::jsonb),
 'origins',coalesce((select jsonb_agg(to_jsonb(q) order by q.origin) from
 (select origin,count(*) filter(where event_kind='view') views,count(*) filter(where event_kind='click') clicks from pintart_private.portal_product_events where occurred_on between d1 and d2 group by origin) q),'[]'::jsonb));
end $$;
revoke all on function pintart_private.portal_record_product(text,jsonb),pintart_private.portal_product_report(jsonb) from public,anon,authenticated,service_role;

-- The public API stays invoker; the private gateway checks customer identity
-- before its restricted operations and delegates existing actions to their guards.
create function pintart_private.portal_gateway(action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare cid text; result jsonb; p jsonb; d date; sid text; reqs jsonb; revised jsonb; t jsonb; alt text; sv pintart_core.services%rowtype; cl pintart_core.clients%rowtype;
begin
 if jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>12000 then raise exception 'Dados inválidos.' using errcode='22023';end if;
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
  if action in ('request','wait_join','wait_accept','change_request') then perform 1 from pintart_private.state_head where id=1 for update;else perform 1 from pintart_private.state_head where id=1 for share;end if;
  reqs:=pintart_private.portal_requirements(cid);
  if action='requirements' then return reqs;end if;
  if action='accept_requirements' then
   perform pintart_private.portal_accept_items(cid,reqs,args->'accepted');return jsonb_build_object('ok',true);
  end if;
  if jsonb_array_length(reqs)>0 then raise exception 'Leia e confirme os termos e comunicados atualizados antes de agendar.' using errcode='22023';end if;
 end if;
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
 if action='catalog' then return result||jsonb_build_object('content',pintart_private.portal_content());end if;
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
end $$;
revoke all on function pintart_private.portal_requirements(text),pintart_private.portal_accept_items(text,jsonb,jsonb),pintart_private.portal_price_item(text,date),pintart_private.portal_gateway(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function pintart_private.portal_gateway(text,jsonb) to authenticated;
create or replace function public.pintart_portal(action text,args jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' return pintart_private.portal_gateway(action,args);
revoke all on function public.pintart_portal(text,jsonb) from public,anon,authenticated;
grant execute on function public.pintart_portal(text,jsonb) to authenticated;

CREATE OR REPLACE FUNCTION pintart_private.pintart_phone_portal(token text, action text, args jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s pintart_private.phone_portal_session%rowtype;
 old_sub text:=coalesce(current_setting('request.jwt.claim.sub',true),'');
 old_claims text:=coalesce(current_setting('request.jwt.claims',true),'');
 old_phone_hash text:=coalesce(current_setting('pintart.phone_session_hash',true),'');
 result jsonb;
begin
 if coalesce(token,'')!~ '^[a-f0-9]{64}$' then return jsonb_build_object('session_expired',true); end if;
 select * into s from pintart_private.phone_portal_session where token_hash=sha256(convert_to(token,'UTF8')) for update;
 if not found then return jsonb_build_object('session_expired',true); end if;
 if action='logout' then delete from pintart_private.phone_portal_session where token_hash=s.token_hash; return jsonb_build_object('ok',true); end if;
 if s.expires_at<=now() or s.last_used<now()-interval '30 minutes'
 or not pintart_private.phone_portal_link_ok(s.client_id,s.user_id,s.revision,s.identity_hash) then
   delete from pintart_private.phone_portal_session where token_hash=s.token_hash;
   return jsonb_build_object('session_expired',true); end if;
 if action is null or action not in ('catalog','mine','requirements','accept_requirements','product_event','slots','request','cancel','change_slots','change_request','withdraw_change','pix_details','wait_join','wait_accept','wait_withdraw','cashback_request','cashback_withdraw')
 or jsonb_typeof(args) is distinct from 'object' or octet_length(args::text)>10000 then
   raise exception 'Operação inválida.' using errcode='22023'; end if;
 update pintart_private.phone_portal_session set last_used=now() where token_hash=s.token_hash;
 perform set_config('pintart.phone_session_hash',encode(s.token_hash,'hex'),true);
 perform set_config('request.jwt.claim.sub',s.user_id::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',s.user_id,'role','authenticated','aal','aal1')::text,true);
 if pintart_private.portal_identity() is distinct from s.client_id then raise exception 'Acesso negado.' using errcode='42501'; end if;
 result:=pintart_private.portal_gateway(action,args);
 perform set_config('pintart.phone_session_hash',old_phone_hash,true);
 perform set_config('request.jwt.claim.sub',old_sub,true);
 perform set_config('request.jwt.claims',old_claims,true);
 return result;
end $function$;

CREATE OR REPLACE FUNCTION pintart_private.operational_backup()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare h pintart_private.state_head%rowtype; p jsonb; records jsonb; result jsonb;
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
  'portal_product_events',coalesce((select jsonb_agg(to_jsonb(t) order by t.id) from pintart_private.portal_product_events t),'[]'::jsonb)
 );
 result:=jsonb_build_object('source','cloud','scope','operational','schemaVersion',5,'version',h.version,
  'capturedAt',statement_timestamp(),'payload',p,'records',records,
  'counts',(select jsonb_object_agg(k,jsonb_array_length(v)) from jsonb_each(records) e(k,v)));
 -- Keep an explicit size ceiling well below client-side encrypted-file limit.
 if octet_length(result::text)>60000000 then
   raise exception 'Cópia operacional muito grande. Solicite exportação administrativa do banco.' using errcode='54000';end if;
 return result;
end $function$;

