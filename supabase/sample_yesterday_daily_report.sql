-- Complete sample dataset for YESTERDAY ((now() at time zone 'Asia/Colombo')::date - 1)
-- Covers every Daily Report section: Orders (Cash/Card/Transfer, Takeaway/Dining/Party,
-- Discounts, unit_cost_at_sale), Other Income, Expenses, Supplier Payments, Voids, and Cashier Shift.
begin;

do $$
declare
  v_yesterday date := (now() at time zone 'Asia/Colombo')::date - 1;
  v_ts_morning timestamptz := (v_yesterday::text || ' 09:30:00+05:30')::timestamptz;
  v_ts_lunch   timestamptz := (v_yesterday::text || ' 13:15:00+05:30')::timestamptz;
  v_ts_evening timestamptz := (v_yesterday::text || ' 19:45:00+05:30')::timestamptz;
  v_ts_close   timestamptz := (v_yesterday::text || ' 22:30:00+05:30')::timestamptz;

  v_item1 uuid;
  v_item2 uuid;
  v_item3 uuid;
  v_o1 uuid := gen_random_uuid();
  v_o2 uuid := gen_random_uuid();
  v_o3 uuid := gen_random_uuid();
  v_o_void uuid := gen_random_uuid();
  v_purchase_id uuid;
  v_supplier_name text;
  v_invoice text;
  v_pay_id uuid := gen_random_uuid();
begin
  -- Pick up to 3 available menu items
  select id into v_item1 from public.items where is_available = true order by name limit 1;
  select id into v_item2 from public.items where is_available = true order by name offset 1 limit 1;
  select id into v_item3 from public.items where is_available = true order by name offset 2 limit 1;
  if v_item2 is null then v_item2 := v_item1; end if;
  if v_item3 is null then v_item3 := v_item1; end if;

  if v_item1 is null then
    raise exception 'No menu items found in public.items';
  end if;

  -- 1. Completed Orders (Cash Takeaway, Card Dining, Bank Transfer Party)
  insert into public.orders (id, total_amount, discount_amount, payment_method, order_type, status, created_at)
  values
    (v_o1, 2400.00, 100.00, 'cash', 'takeaway', 'completed', v_ts_morning),
    (v_o2, 3200.00, 0.00, 'card', 'dining', 'completed', v_ts_lunch),
    (v_o3, 4500.00, 200.00, 'transfer', 'party', 'completed', v_ts_evening);

  insert into public.order_items (order_id, item_id, item_name, quantity, unit_price, subtotal, unit_cost_at_sale)
  values
    (v_o1, v_item1, 'Sample Item 1', 2, 1250.00, 2500.00, 750.00),
    (v_o2, v_item2, 'Sample Item 2', 2, 1600.00, 3200.00, 950.00),
    (v_o3, v_item3, 'Sample Item 3', 3, 1566.67, 4700.00, 900.00);

  -- 2. Voided Order
  insert into public.orders (id, total_amount, discount_amount, payment_method, order_type, status, created_at)
  values (v_o_void, 850.00, 0.00, 'cash', 'takeaway', 'voided', v_ts_lunch);

  insert into public.order_voids (order_id, reason, voided_at)
  values (v_o_void, 'Customer changed order', v_ts_lunch + interval '5 minutes');

  -- 3. Other Income & General Expenses
  insert into public.finance_entries (id, request_id, entry_date, entry_type, amount, category, note, created_at)
  values
    (gen_random_uuid(), gen_random_uuid(), v_yesterday, 'income', 1500.00, 'Delivery service tip/charge', 'Yesterday event delivery', v_ts_lunch),
    (gen_random_uuid(), gen_random_uuid(), v_yesterday, 'expense', 3500.00, 'Vegetables & Provisions', 'Morning market purchase', v_ts_morning),
    (gen_random_uuid(), gen_random_uuid(), v_yesterday, 'expense', 2200.00, 'Cooking gas', 'Kitchen gas refill', v_ts_evening);

  -- 4. Supplier Payment (if an unpaid/existing supplier purchase exists)
  select p.id, s.name, p.supplier_invoice
    into v_purchase_id, v_supplier_name, v_invoice
  from public.supplier_purchases p
  join public.suppliers s on s.id = p.supplier_id
  order by p.purchase_date desc
  limit 1;

  if v_purchase_id is not null then
    insert into public.supplier_payments (id, purchase_id, amount, payment_method, payment_date, note, created_at)
    values (v_pay_id, v_purchase_id, 2500.00, 'cash', v_yesterday, 'Yesterday partial supplier payout', v_ts_evening);

    insert into public.finance_entries (id, request_id, entry_date, entry_type, amount, category, note, supplier_payment_id, created_at)
    values (
      gen_random_uuid(),
      gen_random_uuid(),
      v_yesterday,
      'expense',
      2500.00,
      'Supplier payment',
      concat_ws(' · ', 'Supplier: ' || v_supplier_name, nullif('Invoice ' || nullif(v_invoice, ''), 'Invoice '), 'Yesterday partial supplier payout'),
      v_pay_id,
      v_ts_evening
    );
  end if;

  -- 5. Cashier Shift (opened & closed yesterday)
  insert into public.cashier_shifts (opened_at, closed_at, opening_cash_cents, expected_cash_cents, actual_cash_cents)
  values (v_ts_morning - interval '30 minutes', v_ts_close, 1000000, 1240000, 1240000);
end $$;

commit;
