-- The portal is invitation-only. Confirmed email alone no longer grants access.
-- Explicit per-client UUID linkage can be revoked independently of Auth.
create table pintart_private.customer_access(
 client_id text primary key references pintart_core.clients(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 email text not null,
 enabled boolean not null,
 revision integer not null check(revision>0),
 changed_at timestamptz not null default now(),
 changed_by uuid not null
);
create unique index customer_access_user_enabled on pintart_private.customer_access(user_id) where enabled;
create table pintart_private.customer_access_events(
 id bigint generated always as identity primary key,
 client_id text not null,
 user_id uuid not null,
 action text not null check(action in ('bind','revoke')),
 actor uuid not null,
 created_at timestamptz not null default now(),
 revision integer not null,
 reason text not null check(length(reason) between 1 and 300)
);
alter table pintart_private.customer_access enable row level security;
alter table pintart_private.customer_access_events enable row level security;
revoke all on pintart_private.customer_access,pintart_private.customer_access_events from public,anon,authenticated;
revoke all on sequence pintart_private.customer_access_events_id_seq from public,anon,authenticated;
create index customer_access_events_client on pintart_private.customer_access_events(client_id,id desc);

-- Candidate check used only to finish an Auth password/invitation link.
-- It returns no customer records and does not grant portal access.
create function pintart_private.portal_candidate_identity() returns text
language sql stable security invoker set search_path='' as $$
 select c.id from auth.users u join pintart_core.clients c on c.email=lower(trim(u.email))
 where u.id=(select auth.uid()) and u.email_confirmed_at is not null
  and (u.banned_until is null or u.banned_until<now())
  and not exists(select 1 from pintart_private.admins a where a.user_id=u.id)
  and ((select auth.jwt()->>'aal')='aal2' or not exists(select 1 from auth.mfa_factors f where f.user_id=u.id and f.status='verified'))
$$;
revoke all on function pintart_private.portal_candidate_identity() from public,anon,authenticated;

create or replace function pintart_private.portal_identity() returns text
language sql stable security definer set search_path='' as $$
 select c.id from pintart_core.clients c join pintart_private.customer_access b on b.client_id=c.id
 where c.id=pintart_private.portal_candidate_identity()
   and b.user_id=(select auth.uid()) and b.enabled and b.email=c.email
$$;
revoke all on function pintart_private.portal_identity() from public,anon,authenticated;

create function pintart_private.customer_activation_allowed() returns boolean
language sql stable security definer set search_path='' as $$
 select (select auth.uid()) is not null and pintart_private.portal_candidate_identity() is not null
$$;
revoke all on function pintart_private.customer_activation_allowed() from public,anon,authenticated;
grant execute on function pintart_private.customer_activation_allowed() to authenticated;
create function public.pintart_customer_activation() returns boolean
language sql stable security invoker set search_path='' as $$
 select pintart_private.customer_activation_allowed()
$$;
revoke all on function public.pintart_customer_activation() from public,anon,authenticated;
grant execute on function public.pintart_customer_activation() to authenticated;

-- Determine unique account eligibility without returning Auth UUIDs or other
-- identities to the browser. Unconfirmed invitees can be linked in advance.
create function pintart_private.customer_candidate(cid text) returns table(uid uuid, state text)
language sql stable security invoker set search_path='' as $$
 with matched as (
  select u.id,u.email_confirmed_at,u.banned_until,
   exists(select 1 from pintart_private.admins a where a.user_id=u.id) is_admin
  from pintart_core.clients c join auth.users u on c.email=lower(trim(u.email))
  where c.id=cid
 ), summary as (select count(*) n from matched)
 select case when summary.n=1 and not m.is_admin and (m.banned_until is null or m.banned_until<now()) then m.id end,
 case when summary.n=0 then 'Sem conta'
      when summary.n>1 then 'Conta duplicada'
      when m.is_admin then 'Conta administrativa'
      when m.banned_until>=now() then 'Conta bloqueada'
      when m.email_confirmed_at is null then 'Confirmação pendente'
      else 'Conta confirmada' end
 from summary left join matched m on summary.n=1
$$;
revoke all on function pintart_private.customer_candidate(text) from public,anon,authenticated;

create function pintart_private.launch_read(v integer) returns jsonb
language sql stable security invoker set search_path='' as $$
 select jsonb_build_object(
  'version',v,'integrity',pintart_core.snapshot_integrity() and (select source_version from pintart_core.sync_cursor where id=1)=v,
  'clients',coalesce((select jsonb_agg(jsonb_build_object(
   'id',c.id,'revision',coalesce(b.revision,0),
   'status',case when b.enabled and (b.user_id is distinct from a.uid or b.email<>c.email) then 'Vínculo divergente'
                 when b.enabled and a.state='Conta confirmada' then 'Acesso liberado'
                 when b.enabled then 'Vínculo aguardando confirmação'
                 when b.client_id is not null then 'Acesso revogado'
                 else a.state end,
   'account',a.state,'can_bind',coalesce(not b.enabled,true) and a.uid is not null,
   'can_revoke',coalesce(b.enabled,false)
  ) order by c.name,c.id)
   from pintart_core.clients c left join pintart_private.customer_access b on b.client_id=c.id
   cross join lateral pintart_private.customer_candidate(c.id) a),'[]'::jsonb)
 )
$$;
revoke all on function pintart_private.launch_read(integer) from public,anon,authenticated;

create function pintart_private.launch_dispatch(action text,args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v integer; cid text; old pintart_private.customer_access%rowtype; a record; contact_email text; newrev integer;
 actor uuid:=(select auth.uid()); reason_text text;
begin
 if actor is null or not (select pintart_private.is_admin()) or (select auth.jwt()->>'aal') is distinct from 'aal2'
 then raise exception 'Acesso administrativo com segundo fator obrigatório.' using errcode='42501';end if;
 if action='status' then
  select version into strict v from pintart_private.state_head where id=1 for share;
  return pintart_private.launch_read(v);
 end if;
 if action not in ('bind','revoke') then raise exception 'Operação inválida.' using errcode='22023';end if;
 select version into strict v from pintart_private.state_head where id=1 for update;
 if args->>'version' is distinct from v::text then raise exception 'Painel desatualizado. Recarregue antes de continuar.' using errcode='40001';end if;
 if not pintart_core.snapshot_integrity() or (select source_version from pintart_core.sync_cursor where id=1) is distinct from v
 then raise exception 'Integridade relacional inválida.' using errcode='23514';end if;
 cid:=args->>'client_id';
 select email into contact_email from pintart_core.clients where id=cid;
 if not found then raise exception 'Cliente inexistente.' using errcode='22023';end if;
 select * into old from pintart_private.customer_access where client_id=cid;
 if args->>'revision' is distinct from coalesce(old.revision,0)::text then raise exception 'Vínculo alterado. Atualize a lista.' using errcode='40001';end if;
 reason_text:=trim(coalesce(args->>'reason',''));
 if length(reason_text) not between 1 and 300 then raise exception 'Informe uma justificativa de até 300 caracteres.' using errcode='22023';end if;
 newrev:=coalesce(old.revision,0)+1;
 if action='bind' then
   if old.enabled then raise exception 'Revogue o vínculo atual antes de liberar outro.' using errcode='22023';end if;
   select * into a from pintart_private.customer_candidate(cid);
   if a.uid is null then raise exception 'Conta única elegível não encontrada. Confira convite e e-mail.' using errcode='22023';end if;
   if exists(select 1 from pintart_private.customer_access b where b.enabled and b.user_id=a.uid and b.client_id<>cid)
   then raise exception 'Esta conta já está vinculada a outra cliente.' using errcode='22023';end if;
   insert into pintart_private.customer_access(client_id,user_id,email,enabled,revision,changed_by)
    values(cid,a.uid,contact_email,true,newrev,actor)
    on conflict(client_id) do update set user_id=excluded.user_id,email=excluded.email,enabled=true,revision=excluded.revision,changed_by=actor,changed_at=now();
   insert into pintart_private.customer_access_events(client_id,user_id,action,actor,revision,reason) values(cid,a.uid,'bind',actor,newrev,reason_text);
 else
   if old.enabled is distinct from true then raise exception 'Acesso já desativado.' using errcode='22023';end if;
   update pintart_private.customer_access set enabled=false,revision=newrev,changed_by=actor,changed_at=now() where client_id=cid;
   insert into pintart_private.customer_access_events(client_id,user_id,action,actor,revision,reason) values(cid,old.user_id,'revoke',actor,newrev,reason_text);
   -- Release temporary holds without deleting historical bookings or requests.
   update pintart_private.portal_waitlist set status='Retirada' where owner_uid=old.user_id and client_id=cid and status in ('Aguardando','Ofertada');
 end if;
 return pintart_private.launch_read(v);
end $$;
revoke all on function pintart_private.launch_dispatch(text,jsonb) from public,anon,authenticated;
grant execute on function pintart_private.launch_dispatch(text,jsonb) to authenticated;
create function public.pintart_launch(action text,args jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' as $$
 select pintart_private.launch_dispatch(action,args)
$$;
revoke all on function public.pintart_launch(text,jsonb) from public,anon,authenticated;
grant execute on function public.pintart_launch(text,jsonb) to authenticated;
