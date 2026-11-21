-- DEVELOPMENT ONLY while sign-in is bypassed. Admin PIN is a client-side UI
-- gate and does not secure these public-key permissions. Remove before release.
-- Apply AFTER void_orders_audit.sql.
begin;
grant execute on function public.void_issued_order(uuid,text,boolean) to anon;
grant execute on function public.get_business_audit_log(text,integer) to anon;
grant select, update on public.orders to anon;
grant select on public.order_items, public.items, public.order_corrections,
  public.stock_adjustments, public.order_voids, public.item_price_changes to anon;
grant update (stock_quantity) on public.items to anon;
grant insert on public.order_voids to anon;

drop policy if exists void_orders_dev on public.orders;
create policy void_orders_dev on public.orders for update to anon
  using (status='completed') with check (status in ('completed','voided'));
drop policy if exists void_tracked_stock_dev on public.items;
create policy void_tracked_stock_dev on public.items for update to anon
  using (stock_quantity is not null)
  with check (stock_quantity is not null and stock_quantity >= 0);
drop policy if exists void_audit_dev on public.order_voids;
create policy void_audit_dev on public.order_voids for insert to anon with check (true);
drop policy if exists read_audit_dev on public.order_voids;
create policy read_audit_dev on public.order_voids for select to anon using (true);
drop policy if exists read_price_audit_dev on public.item_price_changes;
create policy read_price_audit_dev on public.item_price_changes for select to anon using (true);
drop policy if exists read_corrections_dev on public.order_corrections;
create policy read_corrections_dev on public.order_corrections for select to anon using (true);
commit;

-- Cleanup before production: revoke the grants above from anon and drop the
-- void_orders_dev, void_tracked_stock_dev, void_audit_dev, read_audit_dev,
-- read_price_audit_dev and read_corrections_dev policies. Audit broader table
-- grants before revoking.
