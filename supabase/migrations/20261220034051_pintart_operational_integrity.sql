begin;
-- Somente projeto de homologação exclusivo da Pintart.
-- Não move nem apaga cadastros existentes.
alter table pintart_private.admins add column user_id uuid;
update pintart_private.admins a
set user_id=u.id
from auth.users u
where lower(u.email)=a.email and u.email_confirmed_at is not null;
alter table pintart_private.admins alter column user_id set not null;
alter table pintart_private.admins add constraint pintart_admin_uid_unique unique(user_id);
alter table pintart_private.admins add constraint pintart_admin_user_fk foreign key(user_id) references auth.users(id) on delete restrict;

create or replace function pintart_private.is_admin() returns boolean
language sql stable security definer set search_path='' as $$
  select exists (
    select 1 from auth.users u join pintart_private.admins a on a.user_id=u.id and a.email=lower(u.email)
    where u.id=(select auth.uid()) and u.email_confirmed_at is not null
      and (u.banned_until is null or u.banned_until < now())
  );
$$;
revoke all on function pintart_private.is_admin() from public, anon, authenticated;
grant execute on function pintart_private.is_admin() to authenticated;

-- RLS adicional nas tabelas privadas, cujos grants de cliente já estavam revogados.
alter table pintart_private.admins enable row level security;
alter table pintart_private.audit enable row level security;

-- Uma cópia privada da versão imediatamente anterior para recuperação administrativa.
-- A cópia nunca é exposta via Data API nem lida pelo cliente.
create table pintart_private.state_backup(
  id integer primary key check(id=1),
  version integer not null check(version>=0),
  payload jsonb not null,
  original_updated_at timestamptz not null,
  original_updated_by uuid,
  captured_at timestamptz not null default now()
);
alter table pintart_private.state_backup enable row level security;
revoke all on table pintart_private.state_backup from public, anon, authenticated;
insert into pintart_private.state_backup(id,version,payload,original_updated_at,original_updated_by)
select id,version,payload,updated_at,updated_by from public.pintart_state;

create function pintart_private.valid_date(v text) returns boolean
language plpgsql immutable set search_path='' as $$
begin
  if v is null or v !~ '^\d{4}-\d{2}-\d{2}$' then return false; end if;
  return to_char(v::date,'YYYY-MM-DD')=v;
exception when others then return false;
end;
$$;
revoke all on function pintart_private.valid_date(text) from public, anon, authenticated;

create function pintart_private.validate_payload(p jsonb, prior jsonb) returns void
language plpgsql set search_path='' as $$
declare
  k text; r jsonb; l jsonb; old_rec jsonb;
  total integer; distinct_total integer;
  required_arrays text[]:=array['clients','services','appointments','stock','kits','suppliers','ledger','wait','movements','rules','notices','gallery','products','courses','exam','revisions'];
begin
  if jsonb_typeof(p) is distinct from 'object' then
    raise exception 'Estado inválido: objeto obrigatório' using errcode='23514';
  end if;
  foreach k in array required_arrays loop
    if jsonb_typeof(p->k) is distinct from 'array' then raise exception 'Coleção inválida: %',k using errcode='23514'; end if;
    if exists(select 1 from jsonb_array_elements(p->k) x where jsonb_typeof(x) is distinct from 'object' or jsonb_typeof(x->'id') is distinct from 'string' or coalesce(length(x->>'id'),0) not between 1 and 128 or (x->>'id') !~ '^[a-zA-Z0-9_-]+$') then
      raise exception 'Registro sem identificador válido em %',k using errcode='23514';
    end if;
    select count(*),count(distinct x->>'id') into total,distinct_total from jsonb_array_elements(p->k) x;
    if total<>distinct_total then raise exception 'Identificador duplicado em %',k using errcode='23514'; end if;
  end loop;
  if jsonb_typeof(p->'shopping') is distinct from 'object' or jsonb_typeof(p->'settings') is distinct from 'object' then
    raise exception 'Configurações inválidas' using errcode='23514';
  end if;
  if coalesce(p#>>'{settings,start}','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    or coalesce(p#>>'{settings,end}','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    or (p#>>'{settings,start}') >= (p#>>'{settings,end}') then
    raise exception 'Horário do estúdio inválido' using errcode='23514';
  end if;

  for r in select value from jsonb_array_elements(p->'services') loop
    if coalesce(trim(r->>'name'),'')='' or jsonb_typeof(r->'price') is distinct from 'number'
      or jsonb_typeof(r->'duration') is distinct from 'number' or jsonb_typeof(r->'active') is distinct from 'boolean' then
      raise exception 'Serviço inválido' using errcode='23514';
    end if;
    if (r->>'price')::numeric<0 or (r->>'duration')::numeric not between 5 and 1440
      or mod((r->>'duration')::numeric,1)<>0 then raise exception 'Preço ou duração de serviço inválidos' using errcode='23514'; end if;
  end loop;
  for r in select value from jsonb_array_elements(p->'clients') loop
    if coalesce(trim(r->>'name'),'')='' or coalesce(trim(r->>'email'),'')='' or (r->>'email')<>lower(trim(r->>'email'))
      or jsonb_typeof(r->'cashback') is distinct from 'number' or jsonb_typeof(r->'noshow') is distinct from 'number' then raise exception 'Cliente inválida' using errcode='23514'; end if;
    if (r->>'cashback')::numeric<0 or (r->>'noshow')::numeric<0 or mod((r->>'noshow')::numeric,1)<>0 then raise exception 'Fidelidade ou faltas inválidas' using errcode='23514'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(p->'clients') c group by c->>'email' having count(*)>1)
     or exists(select 1 from jsonb_array_elements(p->'clients') c where coalesce(c->>'phone','')<>'' group by c->>'phone' having count(*)>1) then raise exception 'Cliente duplicada' using errcode='23514'; end if;

  for r in select value from jsonb_array_elements(p->'stock') loop
    if coalesce(trim(r->>'name'),'')='' or jsonb_typeof(r->'pack') is distinct from 'number'
      or jsonb_typeof(r->'cost') is distinct from 'number' or jsonb_typeof(r->'sealed') is distinct from 'number'
      or jsonb_typeof(r->'open') is distinct from 'number' or jsonb_typeof(r->'usage') is distinct from 'number'
      or jsonb_typeof(r->'min') is distinct from 'number' then raise exception 'Insumo inválido' using errcode='23514'; end if;
    if (r->>'pack')::numeric<=0 or (r->>'cost')::numeric<0 or (r->>'sealed')::numeric not between 0 and 1000000
      or mod((r->>'sealed')::numeric,1)<>0 or (r->>'open')::numeric not between 0 and (r->>'pack')::numeric
      or (r->>'usage')::numeric<=0 or (r->>'min')::numeric<0 then raise exception 'Saldo ou unidade de estoque inválidos' using errcode='23514'; end if;
  end loop;
  for r in select value from jsonb_array_elements(p->'revisions') loop
    if not pintart_private.valid_date(r->>'date') or jsonb_typeof(r->'price') is distinct from 'number'
      or not exists(select 1 from jsonb_array_elements(p->'services') s where s->>'id'=r->>'service') then raise exception 'Reajuste inválido' using errcode='23514'; end if;
    if (r->>'price')::numeric<0 then raise exception 'Preço de reajuste inválido' using errcode='23514'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(p->'revisions') x group by x->>'service',x->>'date' having count(*)>1) then raise exception 'Data de reajuste duplicada' using errcode='23514'; end if;

  for r in select value from jsonb_array_elements(p->'ledger') loop
    if not pintart_private.valid_date(r->>'date') or jsonb_typeof(r->'amount') is distinct from 'number'
      or coalesce(r->>'type','') not in ('Entrada','Saída') or coalesce(r->>'status','') not in ('Pago','Pendente','A pagar')
      or coalesce(r->>'method','') not in ('Pix','Cartão','Dinheiro','Transferência') then raise exception 'Lançamento financeiro inválido' using errcode='23514'; end if;
    if (r->>'amount')::numeric<0 then raise exception 'Valor financeiro negativo' using errcode='23514'; end if;
    if r ? 'appointmentId' and r ? 'purchaseId' then raise exception 'Lançamento possui duas origens' using errcode='23514'; end if;
    if r ? 'appointmentId' and not exists(select 1 from jsonb_array_elements(p->'appointments') a where a->>'id'=r->>'appointmentId' and a->>'status'='Concluído') then raise exception 'Receita sem atendimento concluído' using errcode='23514'; end if;
    if r ? 'purchaseId' and (r->>'type'<>'Saída' or r->>'status'<>'Pago' or (select count(*) from jsonb_array_elements(p->'movements') m where m->>'type'='Compra' and m->>'purchaseId'=r->>'purchaseId')<>1) then raise exception 'Despesa sem compra correspondente' using errcode='23514'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(p->'ledger') x where x ? 'appointmentId' group by x->>'appointmentId' having count(*)>1)
     or exists(select 1 from jsonb_array_elements(p->'ledger') x where x ? 'purchaseId' group by x->>'purchaseId' having count(*)>1) then raise exception 'Lançamento de origem duplicado' using errcode='23514'; end if;

  for r in select value from jsonb_array_elements(p->'movements') loop
    if not pintart_private.valid_date(r->>'date') or jsonb_typeof(r->'qty') is distinct from 'number'
      or coalesce(r->>'type','') not in ('Compra','Abertura','Baixa','Ajuste')
      or not exists(select 1 from jsonb_array_elements(p->'stock') x where x->>'id'=r->>'product') then raise exception 'Movimentação de estoque inválida' using errcode='23514'; end if;
    if r->>'type'<>'Ajuste' and (r->>'qty')::numeric<=0 then raise exception 'Quantidade de movimentação inválida' using errcode='23514'; end if;
    if r ? 'purchaseId' and (r->>'type'<>'Compra' or (select count(*) from jsonb_array_elements(p->'ledger') m_ledger where m_ledger->>'purchaseId'=r->>'purchaseId')<>1) then raise exception 'Compra sem despesa correspondente' using errcode='23514'; end if;
    if r ? 'appointmentId' and not exists(select 1 from jsonb_array_elements(p->'appointments') a where a->>'id'=r->>'appointmentId' and a->>'status'='Concluído') then raise exception 'Baixa sem atendimento correspondente' using errcode='23514'; end if;
  end loop;
  for r in select value from jsonb_array_elements(p->'appointments') loop
    if not pintart_private.valid_date(r->>'date') or coalesce(r->>'time','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
      or jsonb_typeof(r->'duration') is distinct from 'number' or jsonb_typeof(r->'price') is distinct from 'number'
      or jsonb_typeof(r->'extras') is distinct from 'number'
      or coalesce(r->>'status','') not in ('Pendente','Confirmado','Concluído','Cancelado','No show')
      or not exists(select 1 from jsonb_array_elements(p->'clients') c where c->>'id'=r->>'client')
      or not exists(select 1 from jsonb_array_elements(p->'services') s where s->>'id'=r->>'service') then raise exception 'Agendamento inválido' using errcode='23514'; end if;
    if (r->>'duration')::numeric not between 5 and 1440 or mod((r->>'duration')::numeric,1)<>0
      or (r->>'price')::numeric<0 or (r->>'extras')::numeric not between 0 and 10 or mod((r->>'extras')::numeric,1)<>0
      or extract(hour from (r->>'time')::time)*60+extract(minute from (r->>'time')::time)+(r->>'duration')::numeric>1440 then raise exception 'Duração, preço ou reparos inválidos' using errcode='23514'; end if;
    if r->>'status'='Concluído' then
      if jsonb_typeof(r->'cost') is distinct from 'number' or (r->>'cost')::numeric<0
        or not pintart_private.valid_date(r->>'completedAt') or coalesce(r->>'paymentMethod','') not in ('Pix','Cartão','Dinheiro','Transferência') then raise exception 'Conclusão sem recebimento/custo válido' using errcode='23514'; end if;
      select value into l from jsonb_array_elements(p->'ledger') where value->>'appointmentId'=r->>'id';
      if l is null or l->>'type'<>'Entrada' or l->>'status'<>'Pago' or (l->>'amount')::numeric<>(r->>'price')::numeric
        or l->>'method'<>r->>'paymentMethod' or l->>'date'<>r->>'completedAt' then raise exception 'Recebimento não corresponde ao atendimento' using errcode='23514'; end if;
    end if;
  end loop;

  -- Horários ativos ocupam intervalos sem interseção. O máximo acumulado
  -- também detecta sobreposição com qualquer intervalo anterior.
  if exists(
    with intervals as (
      select a->>'date' as d, (extract(hour from (a->>'time')::time)*60+extract(minute from (a->>'time')::time))::integer as starts,
        (a->>'duration')::integer as duration,a->>'id' as id
      from jsonb_array_elements(p->'appointments') a where a->>'status' in ('Pendente','Confirmado','Concluído')
    ), checked as (
      select starts,max(starts+duration) over(partition by d order by starts,id rows between unbounded preceding and 1 preceding) as previous_end from intervals
    ) select 1 from checked where starts<previous_end
  ) then raise exception 'Conflito de agenda: horários sobrepostos' using errcode='23514'; end if;

  -- Histórico de atendimento e movimentos financeiros de origem não pode
  -- simplesmente desaparecer ou ser reaberto por manipulação direta do JSON.
  for old_rec in select value from jsonb_array_elements(coalesce(prior->'appointments','[]'::jsonb)) loop
    select value into r from jsonb_array_elements(p->'appointments') where value->>'id'=old_rec->>'id';
    if r is null then raise exception 'Atendimento não pode ser excluído: cancele-o' using errcode='23514'; end if;
    if old_rec->>'status' in ('Concluído','Cancelado','No show') and r<>old_rec then raise exception 'Atendimento encerrado é imutável' using errcode='23514'; end if;
    if (r - array['status','cost','completedAt','paymentMethod'])<>(old_rec - array['status','cost','completedAt','paymentMethod']) then raise exception 'Não é permitido substituir os dados originais do agendamento' using errcode='23514'; end if;
  end loop;
  for old_rec in select value from jsonb_array_elements(coalesce(prior->'ledger','[]'::jsonb)) where value ? 'appointmentId' or value ? 'purchaseId' loop
    if not exists(select 1 from jsonb_array_elements(p->'ledger') x where x=old_rec) then raise exception 'Lançamento vinculado é imutável' using errcode='23514'; end if;
  end loop;
  for old_rec in select value from jsonb_array_elements(coalesce(prior->'movements','[]'::jsonb)) loop
    if not exists(select 1 from jsonb_array_elements(p->'movements') x where x=old_rec) then raise exception 'Movimentação de estoque registrada é imutável' using errcode='23514'; end if;
  end loop;
end;
$$;
revoke all on function pintart_private.validate_payload(jsonb,jsonb) from public, anon, authenticated;

create or replace function pintart_private.validate_write() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if (select auth.uid()) is null or not (select pintart_private.is_admin()) then
    raise exception 'Acesso negado' using errcode='42501';
  end if;
  if new.id<>old.id or new.version<>old.version+1 then
    raise exception 'Versão inválida' using errcode='40001';
  end if;
  perform pintart_private.validate_payload(new.payload,old.payload);
  insert into pintart_private.state_backup(id,version,payload,original_updated_at,original_updated_by,captured_at)
    values(old.id,old.version,old.payload,old.updated_at,old.updated_by,now())
    on conflict (id) do update set version=excluded.version,payload=excluded.payload,
      original_updated_at=excluded.original_updated_at,original_updated_by=excluded.original_updated_by,captured_at=excluded.captured_at;
  new.updated_at=now();
  new.updated_by=(select auth.uid());
  insert into pintart_private.audit(version,actor) values(new.version,new.updated_by);
  return new;
end;
$$;
revoke all on function pintart_private.validate_write() from public, anon, authenticated;

-- Se a versão existente não for compatível, abortar a migração sem alterar dados.
do $check$
begin
  perform pintart_private.validate_payload(payload,payload) from public.pintart_state;
end;
$check$;

-- Testes de integridade da migração. As amostras existem apenas na memória.
do $test$
declare base jsonb; a jsonb; b jsonb; invalid jsonb; finished jsonb;
begin
  select payload into base from public.pintart_state where id=1;
  base:=base||'{"clients":[{"id":"fixture_client","name":"Cliente fictícia","email":"fixture@example.invalid","phone":"","cashback":0,"noshow":0}],"services":[{"id":"fixture_service","name":"Serviço fictício","price":50,"duration":60,"active":true}],"stock":[{"id":"fixture_stock","name":"Insumo fictício","pack":10,"cost":20,"sealed":2,"open":0,"usage":1,"min":1}],"revisions":[],"appointments":[],"ledger":[],"movements":[]}'::jsonb;
  a:='{"id":"fixture_a1","client":"fixture_client","service":"fixture_service","date":"2026-12-20","time":"09:00","duration":60,"price":50,"status":"Confirmado","extras":0}'::jsonb;
  b:=a||'{"id":"fixture_a2","time":"10:00"}'::jsonb;
  base:=jsonb_set(base,'{appointments}',jsonb_build_array(a,b));
  perform pintart_private.validate_payload(base,base);
  invalid:=jsonb_set(base,'{stock,0,sealed}','-1'::jsonb);
  begin perform pintart_private.validate_payload(invalid,base); raise exception 'Teste falhou: estoque negativo foi aceito'; exception when check_violation then null; end;
  invalid:=jsonb_set(base,'{appointments,1,time}','"09:30"'::jsonb);
  begin perform pintart_private.validate_payload(invalid,base); raise exception 'Teste falhou: horários sobrepostos foram aceitos'; exception when check_violation then null; end;
  finished:=jsonb_set(base,'{appointments,0}',a||'{"status":"Concluído","cost":10,"completedAt":"2026-12-20","paymentMethod":"Cartão"}'::jsonb);
  begin perform pintart_private.validate_payload(finished,base); raise exception 'Teste falhou: conclusão sem recebimento foi aceita'; exception when check_violation then null; end;
  finished:=jsonb_set(finished,'{ledger}','[{"id":"fixture_receipt","date":"2026-12-20","type":"Entrada","status":"Pago","method":"Cartão","amount":50,"appointmentId":"fixture_a1"}]'::jsonb);
  perform pintart_private.validate_payload(finished,base);
  begin perform pintart_private.validate_payload(base,finished); raise exception 'Teste falhou: histórico foi reaberto'; exception when check_violation then null; end;
end;
$test$;

commit;
