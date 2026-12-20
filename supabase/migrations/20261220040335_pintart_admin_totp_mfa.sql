begin;
-- PINTART: opt-in TOTP. Preserve access until an authenticator is actually verified.
-- The existing private security-definer is already used by SELECT, UPDATE and the write trigger.
-- Keep all existing immutable account binding and email/ban checks.
create or replace function pintart_private.is_admin() returns boolean
language sql stable security definer set search_path='' as $$
  select exists (
    select 1 from auth.users u join pintart_private.admins a on a.user_id=u.id and a.email=lower(u.email)
    where u.id=(select auth.uid()) and u.email_confirmed_at is not null
      and (u.banned_until is null or u.banned_until < now())
      and (
        (select auth.jwt()->>'aal') = 'aal2'
        or not exists (
          select 1 from auth.mfa_factors f
          where f.user_id=u.id and f.status='verified'
        )
      )
  );
$$;
revoke all on function pintart_private.is_admin() from public, anon, authenticated;
grant execute on function pintart_private.is_admin() to authenticated;
commit;
