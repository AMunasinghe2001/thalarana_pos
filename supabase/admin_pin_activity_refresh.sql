-- Extend an already verified Admin PIN session while the Admin is active.
-- The client calls this periodically; it never receives or stores the PIN.
begin;

create or replace function public.refresh_admin_pin_session()
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, private, auth, pg_temp
as $$
declare
  v_session_id text := coalesce(auth.jwt()->>'session_id', '');
begin
  if auth.uid() is null or private.current_staff_role() <> 'admin' then
    raise exception 'Admin account required';
  end if;

  -- PIN-disabled installations do not need a time-limited Admin session.
  if not exists (select 1 from private.admin_pin_secrets where singleton) then
    return true;
  end if;

  update private.admin_pin_sessions
  set verified_until = now() + interval '5 minutes'
  where user_id = auth.uid()
    and auth_session_id = v_session_id
    and verified_until > now();

  return found;
end
$$;

revoke all on function public.refresh_admin_pin_session() from public, anon;
grant execute on function public.refresh_admin_pin_session() to authenticated;

notify pgrst, 'reload schema';
commit;
