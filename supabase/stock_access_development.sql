-- DEVELOPMENT ONLY: for the explicitly requested login-bypassed POS.
-- Allows public-key callers to receive tracked stock, record losses, and read
-- audit history. Apply after inventory.sql, menu_read_access.sql, and
-- stock_adjustments.sql. Replace with staff-role policies before deployment.
-- Do not use this anonymous write policy in a production staff-only POS.
begin;
grant usage on schema public to anon, authenticated;
grant select on public.items to anon, authenticated;
grant update (stock_quantity) on public.items to anon, authenticated;
grant execute on function public.add_item_stock(uuid, integer) to anon, authenticated;
grant select, insert on public.stock_adjustments to anon, authenticated;

drop policy if exists thalarana_tracked_stock_update_dev on public.items;
create policy thalarana_tracked_stock_update_dev on public.items
  for update to anon, authenticated
  using (stock_quantity is not null)
  with check (stock_quantity is not null and stock_quantity >= 0);

drop policy if exists thalarana_stock_adjustments_read_dev on public.stock_adjustments;
create policy thalarana_stock_adjustments_read_dev on public.stock_adjustments
  for select to anon, authenticated using (true);

drop policy if exists thalarana_stock_adjustments_insert_dev on public.stock_adjustments;
create policy thalarana_stock_adjustments_insert_dev on public.stock_adjustments
  for insert to anon, authenticated with check (true);
commit;

-- Inspect access without changing any quantities. Restrictive policies can
-- still deny updates; review rather than dropping unrelated policies.
select tablename, policyname, permissive, roles, cmd, qual, with_check
from pg_policies where schemaname = 'public' and tablename = 'items';

-- When restoring staff authentication, remove the temporary policy:
-- drop policy if exists thalarana_tracked_stock_update_dev on public.items;
-- revoke update (stock_quantity) on public.items from anon;
-- drop policy if exists thalarana_stock_adjustments_read_dev on public.stock_adjustments;
-- drop policy if exists thalarana_stock_adjustments_insert_dev on public.stock_adjustments;
-- revoke select, insert on public.stock_adjustments from anon;
-- Replace it with your approved staff-role policy. Audit pre-existing table
-- grants/policies too, since revoking a column grant doesn't remove table grants.
