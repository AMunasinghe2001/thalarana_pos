-- Apply after cashier_shifts.sql. Returns only display names for identities
-- already recorded on cashier shifts; never exposes email or auth metadata.
begin;

create or replace function public.get_cashier_shift_names(p_user_ids uuid[])
returns table(user_id uuid, display_name text)
language sql stable security definer
set search_path = public, pg_temp as $$
  select u.id,
    coalesce(
      nullif(btrim(u.raw_user_meta_data->>'display_name'), ''),
      nullif(btrim(u.raw_user_meta_data->>'full_name'), ''),
      nullif(btrim(u.raw_user_meta_data->>'name'), '')
    ) as display_name
  from auth.users u
  where u.id = any(p_user_ids)
    and exists (
      select 1 from public.cashier_shifts s where s.opened_by = u.id
    )
    and coalesce(
      nullif(btrim(u.raw_user_meta_data->>'display_name'), ''),
      nullif(btrim(u.raw_user_meta_data->>'full_name'), ''),
      nullif(btrim(u.raw_user_meta_data->>'name'), '')
    ) is not null;
$$;

revoke all on function public.get_cashier_shift_names(uuid[]) from public;
grant execute on function public.get_cashier_shift_names(uuid[]) to anon, authenticated;
notify pgrst, 'reload schema';
commit;
