-- Run AFTER checkout_order.sql in Supabase SQL Editor.
-- Uses existing caller permissions/RLS; does not grant anonymous inventory writes.
begin;
create or replace function public.add_item_stock(p_item_id uuid, p_quantity integer)
returns integer
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_stock integer;
  v_count integer;
begin
  if p_item_id is null or p_quantity is null or p_quantity <= 0 then
    raise exception 'Select an item and enter a positive stock quantity';
  end if;
  -- Lock before inspecting tracking mode so it cannot change concurrently.
  select stock_quantity into v_stock from public.items
    where id = p_item_id for update;
  if not found then raise exception 'Item not found or stock access denied'; end if;
  if v_stock is null then
    raise exception 'Stock is not tracked for this item. Stock receipts are only allowed for tracked items';
  end if;
  -- Tracked zero-stock items can be replenished. Never convert NULL to stock.
  update public.items
    set stock_quantity = stock_quantity + p_quantity
    where id = p_item_id and stock_quantity is not null
    returning stock_quantity into v_stock;
  get diagnostics v_count = row_count;
  if v_count <> 1 then raise exception 'Stock update denied'; end if;
  return v_stock;
end;
$$;

-- Adds received stock and optionally changes the menu selling price in the
-- same database transaction. The existing item price audit trigger records
-- the old and new prices when a real price change occurs.
create or replace function public.add_item_stock_with_price(
  p_item_id uuid,
  p_quantity integer,
  p_new_price numeric
)
returns integer
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_stock integer;
  v_count integer;
begin
  if p_item_id is null or p_quantity is null or p_quantity <= 0 then
    raise exception 'Select an item and enter a positive stock quantity';
  end if;
  if p_new_price is null or p_new_price < 0 or p_new_price > 99999999.99 then
    raise exception 'Enter a valid new selling price';
  end if;

  select stock_quantity into v_stock
    from public.items where id = p_item_id for update;
  if not found then raise exception 'Item not found or stock access denied'; end if;
  if v_stock is null then
    raise exception 'Stock is not tracked for this item. Stock receipts are only allowed for tracked items';
  end if;

  update public.items
    set stock_quantity = stock_quantity + p_quantity,
        price = p_new_price
    where id = p_item_id and stock_quantity is not null
    returning stock_quantity into v_stock;
  get diagnostics v_count = row_count;
  if v_count <> 1 then raise exception 'Stock and price update denied'; end if;
  return v_stock;
end;
$$;
notify pgrst, 'reload schema';
commit;
