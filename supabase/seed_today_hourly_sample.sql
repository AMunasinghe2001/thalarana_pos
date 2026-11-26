-- Seed Today with multiple completed orders across 6 AM to 11 PM
-- Run this in Supabase SQL editor to view realistic hourly chart curves for Today.

begin;

do $$
declare
  v_today date := (now() at time zone 'Asia/Colombo')::date;
  v_item record;
  v_order_id uuid;
  v_hours int[] := array[7, 8, 9, 11, 12, 13, 14, 16, 18, 19, 20, 21, 22];
  v_h int;
  v_amount numeric;
  v_num int;
begin
  -- Select an available item
  select id, price into v_item from public.items where is_available = true and price > 0 limit 1;
  if v_item.id is null then
    raise exception 'No items found in items table. Create items first.';
  end if;

  foreach v_h in array v_hours loop
    -- Generate 1-3 orders for each active hour
    for v_num in 1..(1 + (v_h % 3)) loop
      v_order_id := gen_random_uuid();
      v_amount := v_item.price * (1 + (v_num % 2));

      insert into public.orders (
        id, order_type, payment_method, status, total_amount, discount_amount,
        created_at, demo_batch
      ) values (
        v_order_id,
        case when v_num % 3 = 0 then 'dining' when v_num % 2 = 0 then 'party' else 'takeaway' end,
        case when v_num % 2 = 0 then 'cash' else 'card' end,
        'completed',
        v_amount,
        0,
        ((v_today::text || ' ' || lpad(v_h::text, 2, '0') || ':' || lpad((v_num * 17)::text, 2, '0') || ':00')::timestamp at time zone 'Asia/Colombo'),
        'today_hourly_sample'
      );

      insert into public.order_items (
        id, order_id, item_id, quantity, unit_price, subtotal
      ) values (
        gen_random_uuid(),
        v_order_id,
        v_item.id,
        (1 + (v_num % 2)),
        v_item.price,
        v_amount
      );
    end loop;
  end loop;

  -- Add a couple of income and expense entries for today
  insert into public.finance_entries (
    id, request_id, entry_date, entry_type, amount, category, note, created_at, demo_batch
  ) values
  (
    gen_random_uuid(),
    gen_random_uuid(),
    v_today,
    'expense',
    3500.00,
    'Vegetables & Provisions',
    'Morning market purchase',
    ((v_today::text || ' 08:30:00')::timestamp at time zone 'Asia/Colombo'),
    'today_hourly_sample'
  ),
  (
    gen_random_uuid(),
    gen_random_uuid(),
    v_today,
    'income',
    1500.00,
    'Delivery service tip/charge',
    'Afternoon event service',
    ((v_today::text || ' 14:15:00')::timestamp at time zone 'Asia/Colombo'),
    'today_hourly_sample'
  ),
  (
    gen_random_uuid(),
    gen_random_uuid(),
    v_today,
    'expense',
    2200.00,
    'Gas refill',
    'Evening kitchen gas',
    ((v_today::text || ' 19:45:00')::timestamp at time zone 'Asia/Colombo'),
    'today_hourly_sample'
  );

end $$;

commit;
