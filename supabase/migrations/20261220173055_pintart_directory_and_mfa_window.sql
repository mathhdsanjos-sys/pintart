-- Freshness of the signed TOTP AMR, fixed at verification, independent of token refresh.
-- Existing AAL1 bootstrap before configuring a factor is preserved.
create or replace function pintart_private.is_admin() returns boolean
language sql stable security definer set search_path='' as $$
 select exists (
  select 1 from auth.users u join pintart_private.admins a on a.user_id=u.id and a.email=lower(u.email)
  where u.id=(select auth.uid()) and u.email_confirmed_at is not null
   and (u.banned_until is null or u.banned_until < now())
   and (
    not exists(select 1 from auth.mfa_factors f where f.user_id=u.id and f.status='verified')
    or (
     (select auth.jwt()->>'aal')='aal2'
     and exists(select 1 from auth.sessions s where s.id::text=(select auth.jwt()->>'session_id') and s.user_id=u.id)
     and exists(
       select 1 from jsonb_array_elements(case when jsonb_typeof((select auth.jwt()->'amr'))='array' then (select auth.jwt()->'amr') else '[]'::jsonb end) m
       where m->>'method' in ('totp','mfa/totp')
        and case when jsonb_typeof(m->'timestamp')='number' then
          (m->>'timestamp')::numeric > extract(epoch from now())-2592000
          and (m->>'timestamp')::numeric <= extract(epoch from now())+60
         else false end
     )
    )
   )
 );
$$;
revoke all on function pintart_private.is_admin() from public,anon,authenticated;
grant execute on function pintart_private.is_admin() to authenticated;

create function pintart_private.validate_directory(p jsonb,prior jsonb) returns void
language plpgsql stable security invoker set search_path='' as $$
declare r jsonb; old_r jsonb; k text; suppliers jsonb; inventory jsonb; previous_quotes jsonb; previous_moves jsonb; s jsonb; i jsonb; q numeric; n numeric;
 today date:=(now() at time zone 'America/Sao_Paulo')::date;
begin
 suppliers:=pintart_private.record_lookup(p->'suppliers','id');
 inventory:=pintart_private.record_lookup(p->'stock','id');
 previous_moves:=pintart_private.record_lookup(prior->'movements','id');
 for r in select value from jsonb_array_elements(p->'suppliers') loop
   -- Legacy contacts without expanded fields remain unchanged.
   if r ? 'active' and jsonb_typeof(r->'active') is distinct from 'boolean' then raise exception 'Situação do fornecedor inválida.' using errcode='23514';end if;
   if r ? 'active' and (length(trim(coalesce(r->>'name',''))) not between 1 and 150 or coalesce(r->>'cat','') not in ('Materiais','Manutenção predial','Equipamentos','Descartáveis','Outros')) then raise exception 'Cadastro de fornecedor inválido.' using errcode='23514';end if;
   foreach k in array array['contact','email','city','website','terms','notes'] loop
     if r ? k and (jsonb_typeof(r->k) is distinct from 'string' or length(r->>k)>(case k when 'email' then 254 when 'website' then 500 when 'terms' then 500 when 'notes' then 1000 else 120 end))
     then raise exception 'Campo do fornecedor inválido: %',k using errcode='23514';end if;
   end loop;
   if r ? 'active' and coalesce(r->>'phone','')<>'' and coalesce(r->>'phone','') !~ '^\+55[0-9]{10,11}$' then raise exception 'WhatsApp do fornecedor inválido.' using errcode='23514';end if;
   if coalesce(r->>'website','')<>'' and (r->>'website')!~ '^https://[^[:space:]]+$' then raise exception 'Site do fornecedor inválido.' using errcode='23514';end if;
 end loop;
 if p ? 'supplierQuotes' then
  if jsonb_typeof(p->'supplierQuotes') is distinct from 'array' then raise exception 'Cotações inválidas.' using errcode='23514';end if;
  if exists(select 1 from jsonb_array_elements(p->'supplierQuotes') x where jsonb_typeof(x) is distinct from 'object' or jsonb_typeof(x->'id') is distinct from 'string' or coalesce(x->>'id','')!~ '^[A-Za-z0-9_-]{1,128}$')
   or exists(select 1 from jsonb_array_elements(p->'supplierQuotes') x group by x->>'id' having count(*)>1)
   or exists(select 1 from jsonb_array_elements(p->'supplierQuotes') x group by x->>'supplier',x->>'product',x->>'date' having count(*)>1)
  then raise exception 'Cotação duplicada ou inválida.' using errcode='23514';end if;
 end if;
 previous_quotes:=pintart_private.record_lookup(coalesce(prior->'supplierQuotes','[]'::jsonb),'id');
 for r in select value from jsonb_array_elements(coalesce(p->'supplierQuotes','[]'::jsonb)) loop
  s:=suppliers->(r->>'supplier');i:=inventory->(r->>'product');old_r:=previous_quotes->(r->>'id');
  if s is null or i is null or not pintart_private.fiscal_date(r->>'date') or r->>'date'>today::text
   or jsonb_typeof(r->'validUntil') is distinct from 'string'
   or (r->>'validUntil'<>'' and (not pintart_private.fiscal_date(r->>'validUntil') or r->>'validUntil'<r->>'date'))
   or jsonb_typeof(r->'qty') is distinct from 'number' or coalesce(r->>'qty','')!~ '^[1-9][0-9]{0,5}$'
   or not pintart_private.fiscal_amount(r->'price',false) or not pintart_private.fiscal_amount(r->'freight',false)
   or jsonb_typeof(r->'packSize') is distinct from 'number' or jsonb_typeof(r->'measure') is distinct from 'string' or length(r->>'measure')>30
   or jsonb_typeof(r->'note') is distinct from 'string' or length(r->>'note')>500
  then raise exception 'Dados da cotação inválidos.' using errcode='23514';end if;
  if (r->>'qty')::numeric>100000 or (r->>'packSize')::numeric<=0 or (r->>'price')::numeric*(r->>'qty')::numeric+(r->>'freight')::numeric>1000000000
  then raise exception 'Quantidade, embalagem ou valor de cotação inválido.' using errcode='23514';end if;
  if r is distinct from old_r and (s->'active'='false'::jsonb or r->'packSize' is distinct from i->'pack' or r->>'measure' is distinct from coalesce(i->>'measure','')) then raise exception 'Cotação exige fornecedor ativo e unidade atual do insumo.' using errcode='23514';end if;
 end loop;
 for r in select value from jsonb_array_elements(p->'movements') x(value) where value ?| array['supplierId','packSize','packageCount','measure'] loop
  old_r:=previous_moves->(r->>'id');i:=inventory->(r->>'product');s:=suppliers->(r->>'supplierId');
  if r->>'type' is distinct from 'Compra' or not r ? 'purchaseId' or jsonb_typeof(r->'supplierId') not in ('string','null')
   or (r->'supplierId' is distinct from 'null'::jsonb and s is null)
   or jsonb_typeof(r->'packSize') is distinct from 'number' or jsonb_typeof(r->'packageCount') is distinct from 'number'
   or coalesce(r->>'packageCount','') !~ '^[1-9][0-9]{0,6}$'
   or jsonb_typeof(r->'measure') is distinct from 'string' or length(r->>'measure')>30
  then raise exception 'Identificação da compra inválida.' using errcode='23514';end if;
  q:=(r->>'packSize')::numeric;n:=(r->>'packageCount')::numeric;
  if q<=0 or n>1000000 or abs(q*n-(r->>'qty')::numeric)>0.000001 then raise exception 'Quantidade da compra incompatível.' using errcode='23514';end if;
  if old_r is null and (r->'packSize' is distinct from i->'pack' or r->>'measure' is distinct from coalesce(i->>'measure','') or s->'active'='false'::jsonb)
  then raise exception 'Fornecedor inativo ou embalagem divergente.' using errcode='23514';end if;
  if exists(select 1 from jsonb_array_elements(coalesce(p->'stockPackages','[]'::jsonb)) b where b->>'purchaseId'=r->>'purchaseId' and b->'supplier' is distinct from r->'supplierId')
  then raise exception 'Fornecedor da embalagem diverge da compra.' using errcode='23514';end if;
 end loop;
end $$;
revoke all on function pintart_private.validate_directory(jsonb,jsonb) from public,anon,authenticated;

CREATE OR REPLACE FUNCTION pintart_private.write_relational_state()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare hv integer; prior jsonb;
begin
 if (select auth.uid()) is null or not (select pintart_private.is_admin()) then raise exception 'Acesso negado' using errcode='42501';end if;
 select version into strict hv from pintart_private.state_head where id=1 for update;
 prior:=pintart_core.reconstruct_state();
 if new.id is distinct from old.id or new.version is distinct from old.version+1 or hv<>old.version or prior is distinct from old.payload
 then raise exception 'Versão inválida. Recarregue os dados.' using errcode='40001';end if;
 if jsonb_typeof(new.payload) is distinct from 'object' or octet_length(new.payload::text)>4000000
 then raise exception 'Documento inválido.' using errcode='23514';end if;
 if not pintart_core.snapshot_integrity() or (select source_version from pintart_core.sync_cursor where id=1) is distinct from hv
 then raise exception 'Dados relacionais inconsistentes.' using errcode='23514';end if;
 perform pintart_private.validate_payload(new.payload,prior);
 perform pintart_private.validate_finance_transition(new.payload,prior);
 perform pintart_private.validate_fiscal(new.payload);
 perform pintart_private.validate_directory(new.payload,prior);
 perform pintart_private.validate_stock_packages(new.payload,prior);
 perform pintart_private.validate_signal_transition(new.payload,prior);
 perform pintart_private.validate_cashback_transition(new.payload,prior);
 insert into pintart_private.state_backup(id,version,payload,original_updated_at,original_updated_by,captured_at)
   values(old.id,old.version,prior,old.updated_at,old.updated_by,now())
   on conflict (id) do update set version=excluded.version,payload=excluded.payload,
     original_updated_at=excluded.original_updated_at,original_updated_by=excluded.original_updated_by,captured_at=excluded.captured_at;
 perform pintart_core.sync_state(new.payload,new.version);
 perform pintart_core.sync_pix_document(new.payload);
 perform pintart_core.sync_document_metadata(new.payload);
 if not pintart_core.snapshot_integrity() or pintart_core.reconstruct_state() is distinct from new.payload
 then raise exception 'Falha de integridade relacional.' using errcode='23514';end if;
 new.updated_at:=now();new.updated_by:=(select auth.uid());
 update pintart_private.state_head set version=new.version,updated_at=new.updated_at,updated_by=new.updated_by where id=1;
 insert into pintart_private.audit(version,actor) values(new.version,new.updated_by);
 return new;
end $function$;
