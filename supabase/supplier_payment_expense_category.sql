-- Adds/reactivates the system expense category used by supplier payment history.
-- Apply after finance_categories.sql and finance_category_rename.sql.
begin;

insert into public.finance_categories(entry_type, name, is_active)
values ('expense', 'Supplier payment', true)
on conflict (entry_type, (lower(name))) do update set is_active = true;

create or replace function public.set_finance_category_active(p_id uuid, p_active boolean)
returns void language plpgsql security invoker set search_path = public as $$
declare v_count integer; v_name text;
begin
  if p_id is null or p_active is null then raise exception 'Invalid category update'; end if;
  select name into v_name from public.finance_categories where id = p_id for update;
  if not found then raise exception 'Category not found or access denied'; end if;
  if lower(v_name) in ('asset purchase', 'supplier payment') then
    raise exception 'System payment categories cannot be archived';
  end if;
  update public.finance_categories set is_active = p_active where id = p_id;
  get diagnostics v_count = row_count;
  if v_count <> 1 then raise exception 'Category not found or access denied'; end if;
end $$;

-- Keep the linked system category protected at the database boundary.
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

  update public.finance_categories set name = btrim(p_name) where id = p_id;
  get diagnostics v_count = row_count;
  if v_count <> 1 then raise exception 'Category was not updated'; end if;
end $$;

revoke all on function public.rename_finance_category(uuid,text) from public, anon;
grant execute on function public.rename_finance_category(uuid,text) to authenticated;
notify pgrst, 'reload schema';
commit;
