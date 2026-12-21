-- Resolve private function references at definition time, without granting anon
-- USAGE on the private schema. Existing token/role checks and grants remain intact.
create or replace function public.pintart_customer_workspace(token text,action text,args jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' return pintart_private.customer_workspace(token,action,args);
create or replace function public.pintart_phone_signup(args jsonb) returns jsonb
language sql security invoker set search_path='' return pintart_private.phone_signup(args);
create or replace function public.pintart_receipt_shared(key text,phone_session text) returns jsonb
language sql security invoker set search_path='' return pintart_private.read_shared_receipt(key,phone_session);

-- Explicit projection for authenticated customers only. The display setting is
-- independent of the signal/payment workflow and defaults to display as requested.
create or replace function pintart_private.portal_content() returns jsonb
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
 'address',left(coalesce(cfg->>'portalAddress',''),600),
 'additional',left(coalesce(cfg->>'portalAdditional',''),4000),
 'days',left(coalesce(cfg->>'days',''),180),
 'start',left(coalesce(cfg->>'start',''),5),
 'end',left(coalesce(cfg->>'end',''),5),
 'pix',case when cfg->'portalShowPix' is distinct from 'false'::jsonb then left(coalesce(cfg->>'pix',''),254) else '' end,
 'pix_name',case when cfg->'portalShowPix' is distinct from 'false'::jsonb and coalesce(cfg->>'pix','')<>'' then left(coalesce(cfg->>'pixName',''),100) else '' end,
 'rules',left(coalesce(cfg->>'portalRules',''),12000),
 'logo',case when cfg->>'portalLogo' ~ '^https://[^[:space:]]+$' then left(cfg->>'portalLogo',2000) else '' end,
 'cover',case when cfg->>'portalCover' ~ '^https://[^[:space:]]+$' then left(cfg->>'portalCover',2000) else '' end,
 'notices',coalesce((select jsonb_agg(jsonb_build_object('name',left(attributes->>'name',150),'text',left(attributes->>'text',4000)) order by ordinal) from
 (select attributes,ordinal from pintart_core.flex_records where collection='notices' and attributes->'active'='true'::jsonb
 and attributes->>'start'<=today and attributes->>'end'>=today order by ordinal limit 30) n),'[]'::jsonb),
 'media',coalesce((select jsonb_agg(jsonb_build_object('type',collection,'title',left(attributes->>'name',150),'description',left(attributes->>'desc',2000),'category',left(attributes->>'cat',60),
 'image',case when attributes->>'image' ~ '^https://[^[:space:]]+$' then left(attributes->>'image',2000) else '' end,
 'url',case when collection<>'gallery' and attributes->>'url' ~ '^https://[^[:space:]]+$' then left(attributes->>'url',2000) else '' end)
 order by collection,ordinal) from (select collection,attributes,ordinal from pintart_core.flex_records where collection in ('gallery','products','courses')
 and attributes->'active'='true'::jsonb order by collection,ordinal limit 100) m),'[]'::jsonb));
 return content;
end $$;
revoke all on function pintart_private.portal_content() from public,anon,authenticated;
grant execute on function pintart_private.portal_content() to authenticated;
