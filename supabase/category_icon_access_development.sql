-- For the current login-bypassed DEVELOPMENT app only.
-- Run AFTER category_icons.sql and menu_read_access.sql in SQL Editor.
-- Public-key callers gain category icon editing; no new name/delete/stock access.
begin;
grant usage on schema public to anon, authenticated;
grant select on public.categories to anon, authenticated;
grant update (icon_key) on public.categories to anon, authenticated;

drop policy if exists thalarana_category_icon_update_dev on public.categories;
create policy thalarana_category_icon_update_dev on public.categories
  for update to anon, authenticated using (true) with check (true);
commit;

-- Existing restrictive policies can still block the update. Inspect them:
select policyname, permissive, roles, cmd, qual, with_check
from pg_policies where schemaname = 'public' and tablename = 'categories';

-- When restoring staff login, replace this with approved staff-only access:
-- drop policy if exists thalarana_category_icon_update_dev on public.categories;
-- revoke update (icon_key) on public.categories from anon;
-- Audit existing grants/policies as table-wide UPDATE grants remain effective.
