-- LEGACY: superseded by admin_pin_policy.sql for the current six-digit PIN
-- flow. Do not apply this after admin_pin_policy.sql.
-- Apply after backend_role_security.sql on installations where that script
-- has already been deployed. Distinguish an uninitialized PIN from a wrong PIN
-- without exposing the stored hash or bypassing Admin role verification.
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
  if coalesce(p_pin, '') !~ '^[0-9]{4}$'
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

revoke all on function public.verify_admin_pin(text) from public, anon;
grant execute on function public.verify_admin_pin(text) to authenticated;

notify pgrst, 'reload schema';
commit;
