-- Apply this entire migration in Supabase SQL Editor before running the new app.
-- NULL stock = untracked (rice/koththu); 0 = tracked but sold out.
begin;

alter table public.orders add column if not exists order_type text not null default 'takeaway';
alter table public.items add column if not exists stock_quantity integer default null;
alter table public.orders add column if not exists discount_amount numeric(10,2) not null default 0;
alter table public.order_items add column if not exists item_name text;
alter table public.order_items add column if not exists line_position integer;
alter table public.orders drop constraint if exists orders_discount_amount_check;
alter table public.orders add constraint orders_discount_amount_check check (discount_amount >= 0);
alter table public.orders drop constraint if exists orders_order_type_check;
alter table public.orders add constraint orders_order_type_check check (order_type in ('takeaway', 'dining', 'party'));
alter table public.items drop constraint if exists items_stock_quantity_check;
alter table public.items add constraint items_stock_quantity_check check (stock_quantity is null or stock_quantity >= 0);

-- Remove the old overload so old clients cannot bypass stock deduction.
drop function if exists public.checkout_order(text, jsonb);
drop function if exists public.checkout_order(text, jsonb, text);

create or replace function public.checkout_order(
  p_payment_method text,
  p_items jsonb,
  p_order_type text default 'takeaway',
  p_discount_amount numeric default 0
) returns integer
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_order_id uuid;
  v_number integer;
  v_total numeric(10,2) := 0;
  v_line record;
  v_item public.items%rowtype;
  v_count integer;
begin
  if p_order_type is null or p_order_type not in ('takeaway', 'dining', 'party') then
    raise exception 'Invalid order type';
  end if;
  if p_payment_method is null or p_payment_method not in ('cash', 'card', 'transfer') then
    raise exception 'Invalid payment method';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' then
    raise exception 'Order lines must be an array';
  end if;
  if jsonb_array_length(p_items) = 0 then raise exception 'Cart is empty'; end if;
  if exists (
    select 1 from jsonb_to_recordset(p_items) as l(item_id uuid, quantity numeric, unit_price numeric)
    where l.item_id is null or l.quantity is null or l.quantity <= 0
      or l.quantity <> trunc(l.quantity) or l.quantity > 2147483647
      or l.unit_price is null or l.unit_price < 0
  ) then raise exception 'Invalid order lines'; end if;
  if (select count(*) <> count(distinct l.item_id)
      from jsonb_to_recordset(p_items) as l(item_id uuid)) then
    raise exception 'Duplicate item lines are not allowed';
  end if;

  -- Deterministic lock ordering avoids deadlocks between competing checkouts.
  -- Locks remain held until the surrounding transaction commits or rolls back.
  for v_line in select * from jsonb_to_recordset(p_items)
    as l(item_id uuid, quantity integer, unit_price numeric) order by l.item_id
  loop
    select * into v_item from public.items where id = v_line.item_id;
    if not found then raise exception 'Item not found or access denied'; end if;
    if v_item.stock_quantity is not null then
      select * into v_item from public.items where id = v_line.item_id for update;
      if not found then raise exception 'Tracked item stock access denied'; end if;
    end if;
    if v_item.is_available is not true then raise exception 'Item % is unavailable', v_item.name; end if;
    if v_item.price < 0 or v_item.price is null then raise exception 'Invalid menu price'; end if;
    -- Persist authoritative menu prices and require the cashier to refresh if changed.
    if v_item.price <> v_line.unit_price then raise exception 'Price changed for %. Refresh the menu', v_item.name; end if;
    if v_item.stock_quantity is not null and v_item.stock_quantity < v_line.quantity then
      raise exception 'Insufficient stock for %: % remaining', v_item.name, v_item.stock_quantity;
    end if;
    v_total := v_total + v_item.price * v_line.quantity;
  end loop;

  if p_discount_amount is null or p_discount_amount < 0 or p_discount_amount > v_total
    or p_discount_amount <> round(p_discount_amount, 2) then
    raise exception 'Discount must be between zero and subtotal, with at most 2 decimals';
  end if;
  insert into public.orders(total_amount, payment_method, status, order_type, discount_amount)
    values (v_total - p_discount_amount, p_payment_method, 'completed', p_order_type, p_discount_amount)
    returning id, order_number into v_order_id, v_number;

  for v_line in select l.*, (
    select position::integer from jsonb_array_elements(p_items) with ordinality as input(line, position)
      where (input.line->>'item_id')::uuid = l.item_id
  ) as line_position from jsonb_to_recordset(p_items)
    as l(item_id uuid, quantity integer, unit_price numeric) order by l.item_id
  loop
    select * into strict v_item from public.items where id = v_line.item_id;
    if v_item.stock_quantity is not null then
      update public.items set stock_quantity = stock_quantity - v_line.quantity
        where id = v_line.item_id and stock_quantity >= v_line.quantity;
      get diagnostics v_count = row_count;
      if v_count <> 1 then raise exception 'Stock update denied or insufficient stock'; end if;
    end if;
    insert into public.order_items(order_id, item_id, quantity, unit_price, subtotal, item_name, line_position)
      values (v_order_id, v_line.item_id, v_line.quantity, v_item.price, v_line.quantity * v_item.price, v_item.name, v_line.line_position);
  end loop;
  return v_number;
end;
$$;

-- Keep the existing invoker/RLS access model. Callers need SELECT on items,
-- UPDATE on tracked items, INSERT/RETURNING on orders, INSERT on order_items,
-- and sequence privileges for order_number, subject to existing RLS policies.
-- This migration does not broaden table permissions or disable RLS.
notify pgrst, 'reload schema';
commit;
