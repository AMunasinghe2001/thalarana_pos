-- Apply after backend_role_security.sql on existing installations.
-- This supersedes admin_pin_missing_status.sql: PINs are 6 digits, disabled
-- means no hash row exists, and status is visible only to Admin sessions.
begin;

create or replace function public.verify_admin_pin(p_pin text)
returns boolean language plpgsql security definer
set search_path = public, private, extensions, auth, pg_temp as $$
declare v_hash text; v_session private.admin_pin_sessions%rowtype;
begin
  if auth.uid() is null or private.current_staff_role() <> 'admin' then
    raise exception 'Admin account required';
  end if;
  if coalesce(auth.jwt()->>'session_id','') = '' then
    raise exception 'A valid authenticated session is required';
  end if;
  select * into v_session from private.admin_pin_sessions
    where user_id = auth.uid() for update;
  if found and v_session.locked_until > now() then
    raise exception 'Too many PIN attempts. Try again later';
  end if;
  select pin_hash into v_hash from private.admin_pin_secrets where singleton;
  if v_hash is null then
    raise exception 'ADMIN_PIN_NOT_CONFIGURED';
  end if;
  if coalesce(p_pin, '') !~ '^[0-9]{6}$'
     or crypt(p_pin, v_hash) <> v_hash then
    insert into private.admin_pin_sessions(user_id, verified_until, failed_attempts, locked_until, auth_session_id)
      values (auth.uid(), now(), 1, null, coalesce(auth.jwt()->>'session_id',''))
    on conflict (user_id) do update set
      failed_attempts = case when private.admin_pin_sessions.locked_until <= now()
        then 1 else private.admin_pin_sessions.failed_attempts + 1 end,
      locked_until = case when private.admin_pin_sessions.failed_attempts >= 4
        then now() + interval '30 seconds' else null end,
      verified_until = now();
    return false;
  end if;
  insert into private.admin_pin_sessions(user_id, verified_until, failed_attempts, locked_until, auth_session_id)
  values (auth.uid(), now() + interval '5 minutes', 0, null, coalesce(auth.jwt()->>'session_id',''))
  on conflict (user_id) do update set
    verified_until = excluded.verified_until, failed_attempts = 0, locked_until = null,
    auth_session_id = excluded.auth_session_id;
  return true;
end $$;

create or replace function public.admin_pin_enabled()
returns boolean language plpgsql stable security definer
set search_path = public, private, auth, pg_temp as $$
begin
  if auth.uid() is null or private.current_staff_role() <> 'admin' then
    raise exception 'Admin account required';
  end if;
  return exists (select 1 from private.admin_pin_secrets where singleton);
end $$;

create or replace function public.set_admin_pin(p_pin text)
returns void language plpgsql security definer
set search_path = public, private, extensions, auth, pg_temp as $$
begin
  if auth.uid() is null or private.current_staff_role() <> 'admin' then
    raise exception 'Admin account required';
  end if;
  if coalesce(p_pin, '') !~ '^[0-9]{6}$' then
    raise exception 'PIN must be exactly six digits';
  end if;
  if exists (select 1 from private.admin_pin_secrets where singleton)
     and not private.is_admin_session() then
    raise exception 'Verify the current Admin PIN before changing it';
  end if;
  insert into private.admin_pin_secrets(singleton, pin_hash, updated_at)
  values (true, crypt(p_pin, gen_salt('bf', 12)), now())
  on conflict (singleton) do update
    set pin_hash = excluded.pin_hash, updated_at = now();
  update private.admin_pin_sessions set verified_until = now()
    where user_id = auth.uid();
end $$;

create or replace function public.disable_admin_pin()
returns void language plpgsql security definer
set search_path = public, private, auth, pg_temp as $$
begin
  if auth.uid() is null or private.current_staff_role() <> 'admin' then
    raise exception 'Admin account required';
  end if;
  if exists (select 1 from private.admin_pin_secrets where singleton)
     and not private.is_admin_session() then
    raise exception 'Verify the current Admin PIN before disabling it';
  end if;
  delete from private.admin_pin_secrets where singleton;
  delete from private.admin_pin_sessions;
end $$;

revoke all on function public.verify_admin_pin(text) from public, anon;
revoke all on function public.admin_pin_enabled() from public, anon;
revoke all on function public.set_admin_pin(text) from public, anon;
revoke all on function public.disable_admin_pin() from public, anon;
grant execute on function public.verify_admin_pin(text) to authenticated;
grant execute on function public.admin_pin_enabled() to authenticated;
grant execute on function public.set_admin_pin(text) to authenticated;
grant execute on function public.disable_admin_pin() to authenticated;

notify pgrst, 'reload schema';
commit;
