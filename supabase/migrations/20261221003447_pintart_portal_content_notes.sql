-- Private note-derived durations: no third-party AI, no leakage of note text.
create function pintart_private.note_text(v text) returns text
language sql immutable set search_path='' as $$
 select trim(translate(lower(coalesce(v,'')), 'áàãâäéèêëíìîïóòõôöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'))
$$;
create function pintart_private.note_extra_minutes(notes text, service_name text) returns integer
language sql immutable set search_path='' as $$
 with lines as (
  select trim(x) as line from regexp_split_to_table(pintart_private.note_text(notes), E'[\n;]+') x
 ), matches as (
  select regexp_match(line,'(?:^|[[:space:]])([0-9]{1,3})[[:space:]]*(minutos?|mins?|min)[[:space:]]+a mais[[:space:]]+(no|na|para o|para a)[[:space:]]+(procedimento[[:space:]]+)?(.+)$') m
  from lines where line !~ '\m(nao|sem)\M'
 ), valid as (
  select (m[1])::integer n from matches where m is not null
  and trim(regexp_replace(trim(m[5]), '^[ "' || chr(39) || '“”‘’]+|[ "' || chr(39) || '“”‘’.!?]+$', '', 'g'))=pintart_private.note_text(service_name)
  and (m[1])::integer between 5 and 240
 )
 select case when count(distinct n)=1 then max(n) else 0 end from valid
$$;
revoke all on function pintart_private.note_text(text),pintart_private.note_extra_minutes(text,text) from public,anon,authenticated;
create or replace function pintart_private.portal_quote(p jsonb, cid text, sid text, d date) returns jsonb
language plpgsql stable set search_path='' as $$
declare s pintart_core.services%rowtype; c pintart_core.clients%rowtype;
  today date := (now() at time zone 'America/Sao_Paulo')::date;
  cfg jsonb := p->'settings'; custom_duration text; dur integer; price numeric;
  days_text text; wd text; months integer;
begin
  if coalesce(cfg->>'publicOpen','false') <> 'true' then raise exception 'A agenda online está fechada.' using errcode='22023'; end if;
  if d is null or d<today then raise exception 'Escolha uma data atual ou futura.' using errcode='22023'; end if;
  months := coalesce((cfg->>'months')::integer,3);
  if months not between 1 and 24 or d> (today + make_interval(months=>months))::date then
    raise exception 'Data fora da janela de agendamento.' using errcode='22023';
  end if;
  days_text := translate(lower(coalesce(cfg->>'days','segunda, quarta e quinta')), 'áàãâéêíóôõúç','aaaaeeiooouc');
  wd := (array['domingo','segunda','terca','quarta','quinta','sexta','sabado'])[extract(dow from d)::integer+1];
  -- Deliberately fail closed for unstructured/ambiguous schedules (e.g. ranges).
  days_text := regexp_replace(days_text,'-feira','','g');
  days_text := regexp_replace(days_text,'\s+e\s+',',','g');
  if days_text !~ '^\s*(domingo|segunda|terca|quarta|quinta|sexta|sabado)(\s*,\s*(domingo|segunda|terca|quarta|quinta|sexta|sabado))*\s*$'
    or not exists(select 1 from unnest(string_to_array(days_text,',')) x where trim(x)=wd)
    then raise exception 'Este dia não está liberado para agendamento online.' using errcode='22023'; end if;
  select * into s from pintart_core.services where id=sid and active;
  select * into c from pintart_core.clients where id=cid;
  if s.id is null or c.id is null then raise exception 'Serviço ou cadastro indisponível.' using errcode='22023'; end if;
  if s.maximum_days>0 and c.last_visit is not null and d>c.last_visit+s.maximum_days then
    raise exception 'Prazo de manutenção excedido. Consulte o estúdio.' using errcode='22023';
  end if;
  if c.no_show_count>=coalesce((cfg->>'maxNoShow')::integer,3) and cfg->>'noShowAction'='Bloquear' then
    raise exception 'Agendamento online indisponível. Consulte o estúdio.' using errcode='22023';
  end if;
  select j->'custom'->>sid into custom_duration from jsonb_array_elements(p->'clients') x(j) where j->>'id'=cid;
  dur:=coalesce(custom_duration::integer,s.duration_minutes+pintart_private.note_extra_minutes(
    (select j->>'notes' from jsonb_array_elements(p->'clients') x(j) where j->>'id'=cid),s.name));
  if dur not between 5 and 1440 then raise exception 'Duração inválida.' using errcode='22023'; end if;
  select r.price into price from pintart_core.price_revisions r where r.service_id=sid and r.effective_date<=d order by r.effective_date desc limit 1;
  return jsonb_build_object('duration',dur,'price',coalesce(price,s.base_price),'name',s.name);
end $$;

-- Explicit safe projection: only these public editorial fields are returned.
create function pintart_private.portal_content() returns jsonb
language plpgsql stable security definer set search_path='' as $$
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
 'rules',left(coalesce(cfg->>'portalRules',''),12000),
 'logo',case when cfg->>'portalLogo' ~ '^https://[^[:space:]]+$' then left(cfg->>'portalLogo',2000) else '' end,
 'cover',case when cfg->>'portalCover' ~ '^https://[^[:space:]]+$' then left(cfg->>'portalCover',2000) else '' end,
 'notices',coalesce((select jsonb_agg(jsonb_build_object('name',left(attributes->>'name',150),'text',left(attributes->>'text',4000)) order by ordinal) from
 (select attributes,ordinal from pintart_core.flex_records where collection='notices' and attributes->'active'='true'::jsonb
 and attributes->>'start'<=today and attributes->>'end'>=today order by ordinal limit 30) n),'[]'::jsonb),
 'media',coalesce((select jsonb_agg(jsonb_build_object('type',collection,'title',left(attributes->>'name',150),'description',left(attributes->>'desc',2000),
 'image',case when attributes->>'image' ~ '^https://[^[:space:]]+$' then left(attributes->>'image',2000) else '' end,
 'url',case when collection<>'gallery' and attributes->>'url' ~ '^https://[^[:space:]]+$' then left(attributes->>'url',2000) else '' end)
 order by collection,ordinal) from (select collection,attributes,ordinal from pintart_core.flex_records where collection in ('gallery','products','courses')
 and attributes->'active'='true'::jsonb order by collection,ordinal limit 100) m),'[]'::jsonb));
 return content;
end $$;
revoke all on function pintart_private.portal_content() from public,anon,authenticated;
grant execute on function pintart_private.portal_content() to authenticated;
create or replace function public.pintart_portal(action text,args jsonb default '{}'::jsonb) returns jsonb
language plpgsql security invoker set search_path='' as $$
declare result jsonb;
begin
 result:=pintart_private.portal_loyalty_wait(action,args);
 if action='catalog' then return result||jsonb_build_object('content',pintart_private.portal_content());end if;
 return result;
end $$;

-- No real customer changes. Reject ambiguous/negated notes in fixtures.
do $test$
begin
 if pintart_private.note_extra_minutes('demoro cerca de 30 minutos a mais no procedimento "Alongamento"','Alongamento')<>30
 or pintart_private.note_extra_minutes('demoro cerca de 30 minutos a mais no procedimento "Alongamento"','Manutenção')<>0
 or pintart_private.note_extra_minutes('não demoro 30 minutos a mais no procedimento Alongamento','Alongamento')<>0
 or pintart_private.note_extra_minutes('30 minutos a mais no procedimento Alongamento; 40 minutos a mais no procedimento Alongamento','Alongamento')<>0
 then raise exception 'Interpreter fixture failed';end if;
end $test$;
