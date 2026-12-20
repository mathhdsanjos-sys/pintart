-- Administrative fiscal tracking only, not official tax assessment or filing.
create function pintart_private.fiscal_date(v text) returns boolean
language plpgsql immutable security invoker set search_path='' as $$
begin
 if coalesce(v,'') !~ '^(19[0-9]{2}|20[0-9]{2}|21[0-9]{2}|2200)-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$' then return false;end if;
 return to_char(v::date,'YYYY-MM-DD')=v;
exception when datetime_field_overflow or invalid_datetime_format then return false;
end $$;

create function pintart_private.fiscal_amount(v jsonb, optional boolean) returns boolean
language plpgsql immutable security invoker set search_path='' as $$
declare n numeric;
begin
 if v='null'::jsonb then return optional; end if;
 if jsonb_typeof(v) is distinct from 'number' then return false;end if;
 n:=(v#>>'{}')::numeric;
 return n between 0 and 1000000000 and n=round(n,2);
end $$;

create function pintart_private.validate_fiscal(p jsonb) returns void
language plpgsql stable security invoker set search_path='' as $$
declare k text; r jsonb; y jsonb; profiles jsonb; appointments jsonb; a jsonb;
 today date:=(now() at time zone 'America/Sao_Paulo')::date;
 yr text:='^(19[0-9]{2}|20[0-9]{2}|21[0-9]{2})$';
 mo text:='^(19[0-9]{2}|20[0-9]{2}|21[0-9]{2})-(0[1-9]|1[0-2])$';
begin
 foreach k in array array['fiscalYears','fiscalMonths','fiscalTasks','fiscalInvoices'] loop
  if not p ? k then continue;end if;
  if jsonb_typeof(p->k) is distinct from 'array' then raise exception 'Coleção fiscal inválida: %',k using errcode='23514';end if;
  if exists(select 1 from jsonb_array_elements(p->k) x where jsonb_typeof(x) is distinct from 'object' or jsonb_typeof(x->'id') is distinct from 'string' or coalesce(x->>'id','') !~ '^[A-Za-z0-9_-]{1,128}$')
    or exists(select 1 from jsonb_array_elements(p->k) x group by x->>'id' having count(*)>1)
  then raise exception 'Identificador fiscal inválido ou duplicado: %',k using errcode='23514';end if;
 end loop;
 profiles:=pintart_private.record_lookup(coalesce(p->'fiscalYears','[]'::jsonb),'id');
 appointments:=pintart_private.record_lookup(p->'appointments','id');
 for r in select value from jsonb_array_elements(coalesce(p->'fiscalYears','[]'::jsonb)) loop
  if r->>'id' !~ yr or coalesce(r->>'regime','') not in ('MEI','Simples Nacional','Outro')
   or jsonb_typeof(r->'startMonth') is distinct from 'number' or coalesce(r->>'startMonth','') !~ '^([1-9]|1[0-2])$'
   or not pintart_private.fiscal_amount(r->'limit',true)
   or r->'limit'='0'::jsonb or (r->>'id'='2026' and r->>'regime'='MEI' and r->'limit' is distinct from 'null'::jsonb)
  then raise exception 'Configuração fiscal inválida.' using errcode='23514';end if;
 end loop;
 for r in select value from jsonb_array_elements(coalesce(p->'fiscalMonths','[]'::jsonb)) loop
  y:=profiles->left(r->>'id',4);
  if r->>'id' !~ mo or y is null or (r->>'id')>to_char(today,'YYYY-MM')
   or not pintart_private.fiscal_amount(r->'gross',false)
   or jsonb_typeof(r->'source') is distinct from 'string' or length(trim(coalesce(r->>'source',''))) not between 1 and 300
   or not pintart_private.fiscal_date(r->>'recordedAt') or r->>'recordedAt'>today::text
  then raise exception 'Competência ou receita fiscal inválida.' using errcode='23514';end if;
  if right(r->>'id',2)::int<(y->>'startMonth')::int then raise exception 'Competência anterior ao início declarado.' using errcode='23514'; end if;
 end loop;
 for r in select value from jsonb_array_elements(coalesce(p->'fiscalTasks','[]'::jsonb)) loop
  if coalesce(r->>'year','') !~ yr or not (coalesce(r->>'competence','')=r->>'year' or (coalesce(r->>'competence','') ~ mo and left(r->>'competence',4)=r->>'year'))
   or jsonb_typeof(r->'title') is distinct from 'string' or length(trim(coalesce(r->>'title',''))) not between 1 and 120
   or not pintart_private.fiscal_date(r->>'due') or not pintart_private.fiscal_amount(r->'amount',true)
   or coalesce(r->>'status','') not in ('Pendente','Concluído') or jsonb_typeof(r->'completedAt') is distinct from 'string'
   or (r->>'status'='Concluído' and (not pintart_private.fiscal_date(r->>'completedAt') or r->>'completedAt'>today::text))
   or (r->>'status'='Pendente' and r->>'completedAt'<>'')
   or jsonb_typeof(r->'receiptRef') is distinct from 'string' or length(r->>'receiptRef')>200
   or jsonb_typeof(r->'note') is distinct from 'string' or length(trim(coalesce(r->>'note',''))) not between 1 and 500
  then raise exception 'Obrigação fiscal inválida.' using errcode='23514';end if;
 end loop;
 for r in select value from jsonb_array_elements(coalesce(p->'fiscalInvoices','[]'::jsonb)) loop
  a:=appointments->(r->>'id');
  if a is null or a->>'status' is distinct from 'Concluído' or not pintart_private.fiscal_date(a->>'completedAt')
   or coalesce(r->>'status','') not in ('A conferir','Emitida externamente','Não aplicável (validado)')
   or jsonb_typeof(r->'reference') is distinct from 'string' or length(r->>'reference')>200
   or jsonb_typeof(r->'note') is distinct from 'string' or length(r->>'note')>500
   or (r->>'status'='Emitida externamente' and length(trim(r->>'reference'))=0)
   or (r->>'status'='Não aplicável (validado)' and length(trim(r->>'note'))=0)
   or not pintart_private.fiscal_date(r->>'recordedAt') or r->>'recordedAt'>today::text
  then raise exception 'Referência de nota fiscal inválida.' using errcode='23514';end if;
 end loop;
end $$;
revoke all on function pintart_private.fiscal_date(text),pintart_private.fiscal_amount(jsonb,boolean),pintart_private.validate_fiscal(jsonb) from public,anon,authenticated;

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
