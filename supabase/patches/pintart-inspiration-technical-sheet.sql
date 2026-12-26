-- Pintart: ficha técnica por inspiração (não altera registros existentes).
-- Aplicar somente após validação em homologação e antes do deploy dos dois portais.
-- Requer as funções verificadas em produção em 25/12/2026; aborta se houver mudanças concorrentes.
begin;
create or replace function pintart_private.validate_inspiration_sheet(p jsonb,cid text,sid text,d date,ref text,chosen jsonb)
returns void language plpgsql stable set search_path to '' as $$
declare attrs jsonb; variant jsonb; fixed jsonb; repairs jsonb; confirmed jsonb; item jsonb;
begin
 if nullif(ref,'') is null or left(ref,7)='upload:' then return; end if;
 select g.attributes into attrs from pintart_core.flex_records g where g.collection='gallery' and g.row_id=ref;
 -- Referências antigas continuam válidas para solicitações e ofertas anteriores.
 -- A interface não inicia novas reservas de álbum até que sua ficha seja configurada.
 if attrs is null or attrs->>'galleryRole' is distinct from 'inspiration' or not (attrs ? 'inspirationVariants') then return; end if;
 if pintart_private.portal_inspiration(sid,ref,cid) is null or jsonb_typeof(attrs->'inspirationVariants') is distinct from 'array' then
   raise exception 'Ficha técnica indisponível. Escolha uma inspiração atualizada.' using errcode='22023';
 end if;
 select x into variant from jsonb_array_elements(attrs->'inspirationVariants') x where x->>'serviceId'=sid;
 if variant is null or jsonb_typeof(variant->'fixed') is distinct from 'array' or jsonb_typeof(variant->'repairs') is distinct from 'array' then
   raise exception 'Ficha técnica inválida. Consulte o estúdio.' using errcode='22023';
 end if;
 fixed:=variant->'fixed'; repairs:=variant->'repairs';
 -- Canonical server catalogue checks allowed associations, quantities and current pricing.
 perform pintart_private.booking_addon_lines(p,sid,d,fixed);
 confirmed:=pintart_private.booking_addon_lines(p,sid,d,chosen);
 for item in select value from jsonb_array_elements(fixed) loop
   if not exists(select 1 from jsonb_array_elements(confirmed) z where z->>'id'=item->>'id' and z->'qty'=item->'qty') then
     raise exception 'A decoração inclusa na inspiração não pode ser removida ou alterada.' using errcode='22023';
   end if;
 end loop;
 for item in select value from jsonb_array_elements(confirmed) loop
   if not exists(select 1 from jsonb_array_elements(fixed) z where z->>'id'=item->>'id') and not (repairs ? (item->>'id')) then
     raise exception 'Somente os reparos previstos na ficha técnica podem ser acrescentados.' using errcode='22023';
   end if;
 end loop;
end $$;
revoke all on function pintart_private.validate_inspiration_sheet(jsonb,text,text,date,text,jsonb) from public,anon,authenticated;

do $patch$
declare definition text:=pg_get_functiondef('pintart_private.portal_dispatch(text,jsonb)'::regprocedure);
begin
 if position($after$    perform pintart_private.validate_inspiration_sheet(p,cid,sid,d,args->>'inspiration_id',args->'addons');
    quote:=pintart_private.portal_quote_addons(p,cid,sid,d,args->'addons');$after$ in definition)>0 then return; end if;
 if md5(definition)<>'8b7f9b64fb6e04ecb4a36c34151eecd3' or position($before$    quote:=pintart_private.portal_quote_addons(p,cid,sid,d,args->'addons');$before$ in definition)=0 then
   raise exception 'Função portal_dispatch mudou desde a homologação; revise a migração.';
 end if;
 execute replace(definition,$before$    quote:=pintart_private.portal_quote_addons(p,cid,sid,d,args->'addons');$before$,$after$    perform pintart_private.validate_inspiration_sheet(p,cid,sid,d,args->>'inspiration_id',args->'addons');
    quote:=pintart_private.portal_quote_addons(p,cid,sid,d,args->'addons');$after$);
end $patch$;
do $patch$
declare definition text:=pg_get_functiondef('pintart_private.portal_gateway(text,jsonb)'::regprocedure);
begin
 if position($after$ if action='wait_join' then
  select payload into p from public.pintart_state where id=1;
  perform pintart_private.validate_inspiration_sheet(p,cid,args->>'service_id',(args->>'date')::date,args->>'inspiration_id',args->'addons');
 end if;
 result:=pintart_private.portal_loyalty_wait(action,args);$after$ in definition)>0 then return; end if;
 if md5(definition)<>'0c11da7aef04537c411ca1c1d4ab9e5a' or position($before$ result:=pintart_private.portal_loyalty_wait(action,args);$before$ in definition)=0 then
   raise exception 'Função portal_gateway mudou desde a homologação; revise a migração.';
 end if;
 execute replace(definition,$before$ result:=pintart_private.portal_loyalty_wait(action,args);$before$,$after$ if action='wait_join' then
  select payload into p from public.pintart_state where id=1;
  perform pintart_private.validate_inspiration_sheet(p,cid,args->>'service_id',(args->>'date')::date,args->>'inspiration_id',args->'addons');
 end if;
 result:=pintart_private.portal_loyalty_wait(action,args);$after$);
end $patch$;
do $patch$
declare definition text:=pg_get_functiondef('pintart_private.customer_workspace(text,text,jsonb)'::regprocedure);
begin
 if position($after$'variants',case when jsonb_typeof(attributes->'inspirationVariants')='array' then attributes->'inspirationVariants' else '[]'::jsonb end,'service_id',case when exists$after$ in definition)>0 then return; end if;
 if md5(definition)<>'e4dc375b6ee4d212cefe34e010b57b84' or position($before$'service_id',case when exists$before$ in definition)=0 then
   raise exception 'Função customer_workspace mudou desde a homologação; revise a migração.';
 end if;
 execute replace(definition,$before$'service_id',case when exists$before$,$after$'variants',case when jsonb_typeof(attributes->'inspirationVariants')='array' then attributes->'inspirationVariants' else '[]'::jsonb end,'service_id',case when exists$after$);
end $patch$;
do $patch$
declare definition text:=pg_get_functiondef('pintart_private.portal_inspiration(text,text,text)'::regprocedure);
begin
 if position($after$and (case when g.attributes->>'galleryRole'='inspiration' and jsonb_typeof(g.attributes->'inspirationVariants')='array'
   then exists(select 1 from jsonb_array_elements(g.attributes->'inspirationVariants') variant where variant->>'serviceId'=sid)
   else nullif(g.attributes->>'serviceId','') is null or g.attributes->>'serviceId'=sid end)$after$ in definition)>0 then return; end if;
 if md5(definition)<>'3ca0ed89cbb96e45512a5d386972a025' or position($before$and (nullif(g.attributes->>'serviceId','') is null or g.attributes->>'serviceId'=sid)$before$ in definition)=0 then
   raise exception 'Função portal_inspiration mudou desde a homologação; revise a migração.';
 end if;
 execute replace(definition,$before$and (nullif(g.attributes->>'serviceId','') is null or g.attributes->>'serviceId'=sid)$before$,$after$and (case when g.attributes->>'galleryRole'='inspiration' and jsonb_typeof(g.attributes->'inspirationVariants')='array'
   then exists(select 1 from jsonb_array_elements(g.attributes->'inspirationVariants') variant where variant->>'serviceId'=sid)
   else nullif(g.attributes->>'serviceId','') is null or g.attributes->>'serviceId'=sid end)$after$);
end $patch$;

do $patch$
declare definition text:=pg_get_functiondef('pintart_private.portal_loyalty_wait(text,jsonb)'::regprocedure);
begin
 if position($after$   perform pintart_private.validate_inspiration_sheet(p,cid,w.service_id,w.desired_date,w.inspiration_id,w.addons);
   base:=pintart_private.portal_dispatch('request',jsonb_build_object('service_id',w.service_id$after$ in definition)>0 then return; end if;
 if md5(definition)<>'b4d719443de35d8190fa0fa8365b9b2d' or position($before$   base:=pintart_private.portal_dispatch('request',jsonb_build_object('service_id',w.service_id$before$ in definition)=0 then
   raise exception 'Função portal_loyalty_wait mudou desde a inspeção; revise a migração.';
 end if;
 execute replace(definition,$before$   base:=pintart_private.portal_dispatch('request',jsonb_build_object('service_id',w.service_id$before$,$after$   perform pintart_private.validate_inspiration_sheet(p,cid,w.service_id,w.desired_date,w.inspiration_id,w.addons);
   base:=pintart_private.portal_dispatch('request',jsonb_build_object('service_id',w.service_id$after$);
end $patch$;

commit;
