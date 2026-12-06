-- Adds a PIN-protected category rename RPC. Historical finance_entries keep
-- their saved category text; future entries use the new category name.
-- Apply after finance_categories.sql and backend_role_security.sql.
begin;

grant update (name) on public.finance_categories to authenticated;

create or replace function public.rename_finance_category(
  p_id uuid,
  p_name text
) returns void
language plpgsql security invoker
set search_path = public, private, auth, pg_temp
as $$
declare
  v_current_name text;
  v_count integer;
begin
  if auth.uid() is null or not private.is_admin_session() then
    raise exception using errcode = '42501', message = 'Verified Admin session required';
  end if;
  if p_id is null or p_name is null
     or length(btrim(p_name)) not between 1 and 80 then
    raise exception 'Enter a valid category name';
  end if;

  select name into v_current_name
  from public.finance_categories
  where id = p_id
  for update;
  if not found then raise exception 'Category not found or access denied'; end if;
  if lower(v_current_name) in ('asset purchase', 'supplier payment') then
    raise exception 'This system payment category is reserved for automatic payments';
  end if;

  update public.finance_categories
  set name = btrim(p_name)
  where id = p_id;
  get diagnostics v_count = row_count;
  if v_count <> 1 then raise exception 'Category was not updated'; end if;
end $$;

revoke all on function public.rename_finance_category(uuid,text) from public, anon;
grant execute on function public.rename_finance_category(uuid,text) to authenticated;

notify pgrst, 'reload schema';
commit;
