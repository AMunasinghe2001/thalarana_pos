-- Complete sample dataset for YESTERDAY ((now() at time zone 'Asia/Colombo')::date - 1)
-- Covers every Daily Report section: Orders (Cash/Card/Transfer, Takeaway/Dining/Party,
-- Discounts, unit_cost_at_sale), Other Income, Expenses, Supplier Payments, Voids, and Cashier Shift.
-- Safe to rerun after a successful run: the dated sample income entry is the
-- marker. An existing cashier shift for yesterday is left untouched.
begin;

do $$
declare
  v_yesterday date := (now() at time zone 'Asia/Colombo')::date - 1;
  v_ts_morning timestamptz := (v_yesterday::text || ' 09:30:00+05:30')::timestamptz;
  v_ts_lunch   timestamptz := (v_yesterday::text || ' 13:15:00+05:30')::timestamptz;
  v_ts_evening timestamptz := (v_yesterday::text || ' 19:45:00+05:30')::timestamptz;
  v_ts_close   timestamptz := (v_yesterday::text || ' 22:30:00+05:30')::timestamptz;

  v_item1 uuid; v_name1 text; v_price1 numeric(10,2);
  v_item2 uuid; v_name2 text; v_price2 numeric(10,2);
  v_item3 uuid; v_name3 text; v_price3 numeric(10,2);
  v_o1 uuid := gen_random_uuid();
  v_o2 uuid := gen_random_uuid();
  v_o3 uuid := gen_random_uuid();
  v_o_void uuid := gen_random_uuid();
  v_purchase_id uuid;
  v_supplier_id uuid;
  v_supplier_name text;
  v_invoice text;
  v_pay_id uuid := gen_random_uuid();
begin
  -- Serialize this sample with the cashier ledger and another copy of itself.
  perform pg_advisory_xact_lock(hashtextextended('thalarana_cashier_shift_ledger', 0));
  if exists (
    select 1 from public.finance_entries
    where entry_date = v_yesterday
      and created_at = v_ts_lunch
      and entry_type = 'income'
      and amount = 1500.00
      and category = 'Delivery service tip/charge'
      and note = 'Yesterday event delivery'
  ) then
    raise notice 'Yesterday sample for % already exists; no rows inserted', v_yesterday;
    return;
  end if;

  -- Pick up to 3 available untracked menu items with their actual prices
  select id, name, price into v_item1, v_name1, v_price1
  from public.items where is_available = true and stock_quantity is null order by name limit 1;
  select id, name, price into v_item2, v_name2, v_price2
  from public.items where is_available = true and stock_quantity is null order by name offset 1 limit 1;
  select id, name, price into v_item3, v_name3, v_price3
  from public.items where is_available = true and stock_quantity is null order by name offset 2 limit 1;

  if v_item1 is null then
    raise exception 'No untracked menu items found in public.items';
  end if;
  if v_item2 is null then v_item2 := v_item1; v_name2 := v_name1; v_price2 := v_price1; end if;
  if v_item3 is null then v_item3 := v_item1; v_name3 := v_name1; v_price3 := v_price1; end if;

  -- 1. Completed Orders (Cash Takeaway, Card Dining, Bank Transfer Party)
  insert into public.orders (id, total_amount, discount_amount, payment_method, order_type, status, created_at)
  values
    (v_o1, greatest(0, v_price1 * 2 - 100.00), 100.00, 'cash', 'takeaway', 'completed', v_ts_morning),
    (v_o2, v_price2 * 2, 0.00, 'card', 'dining', 'completed', v_ts_lunch),
    (v_o3, greatest(0, v_price3 * 3 - 200.00), 200.00, 'transfer', 'party', 'completed', v_ts_evening);

  insert into public.order_items (order_id, item_id, item_name, quantity, unit_price, subtotal, unit_cost_at_sale)
  values
    (v_o1, v_item1, v_name1, 2, v_price1, v_price1 * 2, round(v_price1 * 0.60, 2)),
    (v_o2, v_item2, v_name2, 2, v_price2, v_price2 * 2, round(v_price2 * 0.60, 2)),
    (v_o3, v_item3, v_name3, 3, v_price3, v_price3 * 3, round(v_price3 * 0.60, 2));

  -- 2. Voided Order
  insert into public.orders (id, total_amount, discount_amount, payment_method, order_type, status, created_at)
  values (v_o_void, 850.00, 0.00, 'cash', 'takeaway', 'voided', v_ts_lunch);

  insert into public.order_voids (order_id, receipt_snapshot, reason, voided_at)
  values (
    v_o_void,
    jsonb_build_object('total_amount', 850.00, 'payment_method', 'cash', 'order_type', 'takeaway'),
    'Customer changed order',
    v_ts_lunch + interval '5 minutes'
  );

  -- 3. Other Income & General Expenses
  insert into public.finance_entries (id, request_id, entry_date, entry_type, amount, category, note, created_at)
  values
    (gen_random_uuid(), gen_random_uuid(), v_yesterday, 'income', 1500.00, 'Delivery service tip/charge', 'Yesterday event delivery', v_ts_lunch),
    (gen_random_uuid(), gen_random_uuid(), v_yesterday, 'expense', 3500.00, 'Vegetables & Provisions', 'Morning market purchase', v_ts_morning),
    (gen_random_uuid(), gen_random_uuid(), v_yesterday, 'expense', 2200.00, 'Cooking gas', 'Kitchen gas refill', v_ts_evening);

  -- 4. Supplier Payment & Supplier Return (if an existing supplier purchase exists)
  select p.id, p.supplier_id, s.name, p.supplier_invoice
    into v_purchase_id, v_supplier_id, v_supplier_name, v_invoice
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

    insert into public.supplier_returns (id, client_return_id, supplier_id, purchase_id, return_date, total_amount, note, created_at)
    values (
      gen_random_uuid(),
      gen_random_uuid(),
      v_supplier_id,
      v_purchase_id,
      v_yesterday,
      1200.00,
      'Damaged items returned to supplier',
      v_ts_evening
    );
  end if;

  -- 5. A business day may have only one shift, even if it is already closed.
  -- Never alter or replace a real shift to make room for demonstration data.
  if exists (
    select 1 from public.cashier_shifts
    where (opened_at at time zone 'Asia/Colombo')::date = v_yesterday
  ) then
    raise notice 'Cashier shift for % already exists; sample shift skipped', v_yesterday;
  else
    insert into public.cashier_shifts
      (opened_at, closed_at, opening_cash_cents, expected_cash_cents, actual_cash_cents)
    values
      (v_ts_morning - interval '30 minutes', v_ts_close, 1000000, 1240000, 1240000);
  end if;
end $$;

commit;
