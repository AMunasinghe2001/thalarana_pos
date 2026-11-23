-- Development only: this POS currently opens without Supabase sign-in.
-- Public-key callers can create sales under these policies. Use staff authentication
-- and replace these development policies before using the backend for real sales.
begin;

grant select (id, order_number, client_order_id) on public.orders to anon, authenticated;
grant insert (total_amount, payment_method, status, order_type, discount_amount, client_order_id)
  on public.orders to anon, authenticated;
grant insert (order_id, item_id, quantity, unit_price, subtotal, item_name, line_position, modifiers)
  on public.order_items to anon, authenticated;

do $$
declare
  v_sequence regclass := pg_get_serial_sequence('public.orders', 'order_number')::regclass;
begin
  if v_sequence is not null then
    execute format('grant usage on sequence %s to anon, authenticated', v_sequence);
  end if;
end;
$$;

-- INSERT ... RETURNING and lookup by client_order_id require SELECT visibility.
drop policy if exists thalarana_checkout_receipt_read_dev on public.orders;
create policy thalarana_checkout_receipt_read_dev on public.orders
  for select to anon, authenticated using (status = 'completed' or client_order_id is not null);

drop policy if exists thalarana_checkout_orders_insert_dev on public.orders;
create policy thalarana_checkout_orders_insert_dev on public.orders
  for insert to anon, authenticated with check (
    status = 'completed'
    and total_amount >= 0
    and discount_amount >= 0
    and payment_method in ('cash', 'card', 'transfer')
    and order_type in ('takeaway', 'dining', 'party')
  );

drop policy if exists thalarana_checkout_lines_insert_dev on public.order_items;
create policy thalarana_checkout_lines_insert_dev on public.order_items
  for insert to anon, authenticated with check (
    order_id is not null and item_id is not null
    and quantity > 0 and unit_price >= 0 and subtotal >= unit_price * quantity
  );

notify pgrst, 'reload schema';
commit;
