-- Run in Supabase SQL Editor as the project database administrator.
-- The POS currently bypasses login: allow public menu reads only.
-- Menu/stock become readable by holders of the public project key.
-- No INSERT, UPDATE, DELETE or order-history access is granted here.
begin;
grant usage on schema public to anon, authenticated;
grant select on table public.categories, public.items to anon, authenticated;

drop policy if exists thalarana_menu_categories_read on public.categories;
create policy thalarana_menu_categories_read on public.categories
  as permissive for select to anon, authenticated using (true);

drop policy if exists thalarana_menu_items_read on public.items;
create policy thalarana_menu_items_read on public.items
  as permissive for select to anon, authenticated using (true);

-- Preserve the current RLS setting and all other policies. If restrictive
-- SELECT policies exist, they must also allow these roles to read the menu.
-- This check runs with the same sessionless database role as the current POS.
set local role anon;
select 'categories' as resource, count(*) as visible_rows from public.categories
union all
select 'items', count(*) from public.items
union all
select 'available_items', count(*) from public.items where is_available = true;
reset role;
commit;

-- If visible_rows is still zero although Table Editor shows records, inspect
-- restrictive policies; do not remove unrelated policies blindly.
select tablename, policyname, permissive, roles, cmd, qual
from pg_policies
where schemaname = 'public' and tablename in ('categories', 'items')
order by tablename, policyname;
