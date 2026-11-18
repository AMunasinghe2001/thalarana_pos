-- DEVELOPMENT ONLY for the login-bypassed backend; the app's Admin PIN is local.
-- Public-key callers can read complete sales/receipt data after this is applied.
begin;
grant usage on schema public to anon, authenticated;
grant select on public.orders, public.order_items, public.items to anon, authenticated;
drop policy if exists thalarana_order_history_read_dev on public.orders;
create policy thalarana_order_history_read_dev on public.orders for select to anon, authenticated using (true);
drop policy if exists thalarana_receipt_lines_read_dev on public.order_items;
create policy thalarana_receipt_lines_read_dev on public.order_items for select to anon, authenticated using (true);
-- Item name fallback uses the existing menu_read_access.sql item SELECT policy.
commit;
-- Replace development policies/grants with approved staff RLS before production.
