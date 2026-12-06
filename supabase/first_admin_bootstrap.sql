-- Apply after backend_role_security.sql.
-- In a clean handoff database, allow its only verified Auth user to claim the
-- first app role. This keeps one email/password account for POS and Admin;
-- Admin entry remains protected by the existing Admin PIN flow.
begin;

create or replace function public.bootstrap_first_admin()
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, private, auth, pg_temp
as $$
declare
  v_verified_users integer;
begin
  if auth.uid() is null then
    return false;
  end if;

  -- Serialize simultaneous first sign-ins so only one account can claim Admin.
  perform pg_advisory_xact_lock(741209631);

  if exists (select 1 from private.staff_roles)
     or exists (select 1 from private.admin_pin_secrets) then
    return false;
  end if;

  select count(*) into v_verified_users
  from auth.users
  where email_confirmed_at is not null;

  if v_verified_users <> 1 or not exists (
    select 1 from auth.users
    where id = auth.uid() and email_confirmed_at is not null
  ) then
    return false;
  end if;

  insert into private.staff_roles(user_id, role)
  values (auth.uid(), 'admin')
  on conflict (user_id) do nothing;

  return found;
end;
$$;

revoke all on function public.bootstrap_first_admin() from public, anon;
grant execute on function public.bootstrap_first_admin() to authenticated;

commit;
