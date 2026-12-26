-- Only expose enabled future exceptional hours in released months; no record changes.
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
 'weekly_hours',case when jsonb_typeof(cfg->'weeklyHours')='object' then (select jsonb_object_agg(k,jsonb_build_object('enabled',v->'enabled','start',v->>'start','end',v->>'end','periods',coalesce(v->'periods',jsonb_build_array(jsonb_build_object('start',v->>'start','end',v->>'end'))))) from jsonb_each(cfg->'weeklyHours') q(k,v) where k in ('0','1','2','3','4','5','6')) else null end,
 'special_hours',coalesce((select jsonb_agg(jsonb_build_object('date',x->>'date','enabled',true,'start',x->>'start','end',x->>'end','periods',coalesce(x->'periods',jsonb_build_array(jsonb_build_object('start',x->>'start','end',x->>'end')))) order by x->>'date')
    from jsonb_array_elements(case when jsonb_typeof(cfg->'agendaExceptions')='array' then cfg->'agendaExceptions' else '[]'::jsonb end) x
    where cfg->'publicOpen'='true'::jsonb and x->'enabled'='true'::jsonb
      and x->>'date' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and x->>'date'>=today
      and coalesce(cfg->'openMonths','["2026-12"]'::jsonb) ? left(x->>'date',7)),'[]'::jsonb),
 'pix_bank',case when cfg->'portalShowPix' is distinct from 'false'::jsonb and coalesce(cfg->>'pix','')<>'' then left(coalesce(nullif(trim(cfg->>'pixBank'),''),'Banco Itaú Unibanco S.A.'),100) else '' end,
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
