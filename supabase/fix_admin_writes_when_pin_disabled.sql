-- Apply after backend_role_security.sql.
-- Match database write policies to the app's Admin PIN behavior:
-- Admin writes are allowed when PIN protection is not configured; after a PIN
-- is configured, writes require a valid PIN verification for this Auth session.
begin;

create or replace function private.is_admin_session()
returns boolean
language sql
stable
security definer
set search_path = private, auth, pg_temp
as $$
  select private.current_staff_role() = 'admin'
    and (
      not exists (
        select 1 from private.admin_pin_secrets where singleton
      )
      or exists (
        select 1 from private.admin_pin_sessions s
        where s.user_id = auth.uid()
          and s.verified_until > now()
          and s.auth_session_id = coalesce(auth.jwt()->>'session_id', '')
      )
    )
$$;

revoke all on function private.is_admin_session() from public, anon;
grant execute on function private.is_admin_session() to authenticated;

commit;
