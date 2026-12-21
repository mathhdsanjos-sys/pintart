-- Aplique somente no projeto independente da Pintart, nunca no banco da Mahda Motos.
-- Nenhum registro de impressão, pagamento ou cliente fictício é instalado.
begin;
create schema if not exists pintart_private;
revoke all on schema pintart_private from public, anon, authenticated;
create table pintart_private.admins (
  email text primary key check (email=lower(trim(email)) and length(email)<=320),
  granted_at timestamptz not null default now()
);
revoke all on table pintart_private.admins from public, anon, authenticated;
create function pintart_private.is_admin() returns boolean
language sql stable security definer set search_path='' as $$
  select coalesce(exists (
    select 1 from auth.users u
    join pintart_private.admins a on a.email=lower(u.email)
    where u.id=(select auth.uid()) and u.email_confirmed_at is not null
      and (u.banned_until is null or u.banned_until < now())
  ),false);
$$;
revoke all on function pintart_private.is_admin() from public, anon, authenticated;
grant usage on schema pintart_private to authenticated;
grant execute on function pintart_private.is_admin() to authenticated;
create table public.pintart_state (
  id integer primary key check(id=1),
  version integer not null default 0 check(version>=0),
  payload jsonb not null default '{}'::jsonb check(jsonb_typeof(payload)='object' and octet_length(payload::text)<=4000000),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) on delete set null
);
alter table public.pintart_state enable row level security;
revoke all on table public.pintart_state from public, anon, authenticated;
grant select on table public.pintart_state to authenticated;
grant update(version,payload) on table public.pintart_state to authenticated;
create policy pintart_admin_read on public.pintart_state for select to authenticated
using ((select pintart_private.is_admin()));
create policy pintart_admin_write on public.pintart_state for update to authenticated
using ((select pintart_private.is_admin())) with check ((select pintart_private.is_admin()));
create table pintart_private.audit (
  version integer primary key,
  changed_at timestamptz not null default now(),
  actor uuid
);
revoke all on table pintart_private.audit from public, anon, authenticated;
create function pintart_private.validate_write() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if (select auth.uid()) is null or not (select pintart_private.is_admin()) then
    raise exception 'Acesso negado' using errcode='42501';
  end if;
  if new.id<>old.id or new.version<>old.version+1 then
    raise exception 'Versão inválida' using errcode='40001';
  end if;
  new.updated_at=now();
  new.updated_by=(select auth.uid());
  insert into pintart_private.audit(version,actor) values(new.version,new.updated_by);
  return new;
end;
$$;
revoke all on function pintart_private.validate_write() from public, anon, authenticated;
create trigger pintart_audit_write before update on public.pintart_state
for each row execute function pintart_private.validate_write();
insert into public.pintart_state(id) values(1);
commit;
