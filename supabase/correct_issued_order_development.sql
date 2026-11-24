-- DEVELOPMENT ONLY while sign-in is bypassed. The app PIN is local and does
-- NOT protect this RPC from another holder of the public key. Remove these
-- grants/policies and require authenticated staff before a production rollout.
-- Apply AFTER correct_issued_order.sql if testing with the current anon app.
begin;
grant execute on function public.correct_issued_order(uuid,jsonb,text,text,numeric) to anon;
grant execute on function public.resolve_corrected_item_modifiers(uuid,uuid,jsonb) to anon;
grant select, update on public.orders to anon;
grant select, insert, delete on public.order_items to anon;
grant select on public.items to anon;
grant update (stock_quantity) on public.items to anon;
grant insert on public.order_corrections to anon;
drop policy if exists correct_orders_dev on public.orders;
create policy correct_orders_dev on public.orders for update to anon
  using (status = 'completed') with check (status = 'completed');
drop policy if exists correct_lines_dev on public.order_items;
create policy correct_lines_dev on public.order_items for delete to anon using (true);
drop policy if exists correct_lines_insert_dev on public.order_items;
create policy correct_lines_insert_dev on public.order_items for insert to anon with check (true);
drop policy if exists correct_stock_dev on public.items;
create policy correct_stock_dev on public.items for update to anon
  using (stock_quantity is not null)
  with check (stock_quantity is not null and stock_quantity >= 0);
drop policy if exists correct_audit_dev on public.order_corrections;
create policy correct_audit_dev on public.order_corrections for insert to anon with check (true);
-- The current app deliberately bypasses Supabase sign-in, so its RPC role is
-- anon. Reapply this script after every replacement of correct_issued_order.sql,
-- which explicitly revokes anon EXECUTE. Fail here if the expected RPC is not
-- callable instead of leaving a silent, partially configured development DB.
do $$
begin
  if not has_function_privilege(
    'anon', 'public.correct_issued_order(uuid,jsonb,text,text,numeric)', 'EXECUTE'
  ) or not has_function_privilege(
    'anon', 'public.resolve_corrected_item_modifiers(uuid,uuid,jsonb)', 'EXECUTE'
  ) then
    raise exception 'Anonymous correction RPC access was not granted';
  end if;
end;
$$;
notify pgrst, 'reload schema';
commit;
-- Cleanup before production:
-- revoke execute on function public.correct_issued_order(uuid,jsonb,text,text,numeric) from anon;
-- revoke insert on public.order_corrections from anon;
-- drop policy if exists correct_orders_dev on public.orders;
-- drop policy if exists correct_lines_dev on public.order_items;
-- drop policy if exists correct_lines_insert_dev on public.order_items;
-- drop policy if exists correct_stock_dev on public.items;
-- drop policy if exists correct_audit_dev on public.order_corrections;
-- Audit any broader table grants before revoking them.
