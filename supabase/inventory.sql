-- Run AFTER checkout_order.sql in Supabase SQL Editor.
-- Uses existing caller permissions/RLS; does not grant anonymous inventory writes.
begin;
create or replace function public.add_item_stock(p_item_id uuid, p_quantity integer)
returns integer
language plpgsql
security invoker
set search_path = public
as $$
declare v_stock integer;
begin
  if p_item_id is null or p_quantity is null or p_quantity <= 0 then
    raise exception 'Select an item and enter a positive stock quantity';
  end if;
  -- UPDATE locks the row and increments the latest committed stock value.
  -- NULL becomes tracked stock with this explicit first stock receipt.
  update public.items
    set stock_quantity = coalesce(stock_quantity, 0) + p_quantity
    where id = p_item_id
    returning stock_quantity into v_stock;
  if not found then raise exception 'Item not found or stock update permission denied'; end if;
  return v_stock;
end;
$$;
notify pgrst, 'reload schema';
commit;
