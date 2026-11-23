-- Apply after item_modifiers.sql. Offline outbox entries use a stable client
-- UUID; retrying after a lost response returns the original receipt number.
-- Stock remains server-validated and each transaction stays atomic.
begin;

alter table public.orders
  add column if not exists client_order_id uuid;
create unique index if not exists orders_client_order_id_unique
  on public.orders(client_order_id) where client_order_id is not null;

drop function if exists public.checkout_order(uuid, text, jsonb, text, numeric);

create or replace function public.checkout_order(
  p_client_order_id uuid,
  p_payment_method text,
  p_items jsonb,
  p_order_type text default 'takeaway',
  p_discount_amount numeric default 0
) returns integer language plpgsql security invoker set search_path = public as $$
declare
  v_order_id uuid; v_number integer; v_total numeric(10,2) := 0;
  v_line record; v_item public.items%rowtype; v_count integer;
  v_modifiers jsonb; v_extra numeric(10,2);
begin
  if p_client_order_id is null then raise exception 'Client order ID is required'; end if;
  -- Serialize retries for the same device-generated ID before checking stock.
  perform pg_advisory_xact_lock(hashtextextended(p_client_order_id::text, 0));
  select order_number into v_number from public.orders where client_order_id = p_client_order_id;
  if found then return v_number; end if;

  if p_order_type is null or p_order_type not in ('takeaway','dining','party') then raise exception 'Invalid order type'; end if;
  if p_payment_method is null or p_payment_method not in ('cash','card','transfer') then raise exception 'Invalid payment method'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then raise exception 'Cart is empty'; end if;
  if exists (
    select 1 from jsonb_to_recordset(p_items) as l(item_id uuid, quantity numeric, unit_price numeric)
    where item_id is null or quantity is null or quantity <= 0 or quantity <> trunc(quantity)
      or quantity > 2147483647 or unit_price is null or unit_price < 0
  ) then raise exception 'Invalid order lines'; end if;

  -- Lock tracked items in a stable order and validate aggregate quantities.
  for v_line in select item_id from jsonb_to_recordset(p_items) as l(item_id uuid)
    group by item_id order by item_id loop
    -- RLS UPDATE policies cover tracked stock only. Untracked menu items must
    -- remain readable without requiring a stock UPDATE policy.
    select * into v_item from public.items where id = v_line.item_id;
    if not found then raise exception 'Item not found or access denied'; end if;
    if v_item.stock_quantity is not null then
      select * into v_item from public.items where id = v_line.item_id for update;
      if not found then raise exception 'Tracked item stock access denied'; end if;
    end if;
    if v_item.is_available is not true then raise exception 'Item % is unavailable', v_item.name; end if;
    if v_item.price is null or v_item.price < 0 then raise exception 'Invalid menu price'; end if;
    if exists (select 1 from jsonb_to_recordset(p_items) as l(item_id uuid, unit_price numeric)
      where l.item_id = v_item.id and l.unit_price <> v_item.price) then
      raise exception 'Price changed for %. Refresh the menu', v_item.name;
    end if;
    if v_item.stock_quantity is not null and v_item.stock_quantity <
      (select sum(l.quantity)::integer from jsonb_to_recordset(p_items) as l(item_id uuid, quantity integer) where l.item_id = v_item.id) then
      raise exception 'Insufficient stock for %: % remaining', v_item.name, v_item.stock_quantity;
    end if;
  end loop;

  for v_line in select l.* from jsonb_array_elements(p_items) with ordinality as input(line, position)
    cross join lateral jsonb_to_record(input.line) as l(item_id uuid, quantity integer, unit_price numeric, modifiers jsonb)
    order by input.position loop
    v_modifiers := public.resolve_item_modifiers(v_line.item_id, coalesce(v_line.modifiers, '[]'::jsonb));
    select coalesce(sum((x->>'unit_price')::numeric * (x->>'quantity')::integer), 0)
      into v_extra from jsonb_array_elements(v_modifiers) x;
    select * into strict v_item from public.items where id = v_line.item_id;
    v_total := v_total + v_item.price * v_line.quantity + v_extra;
  end loop;

  if p_discount_amount is null or p_discount_amount < 0 or p_discount_amount > v_total
    or p_discount_amount <> round(p_discount_amount, 2) then raise exception 'Invalid discount'; end if;
  insert into public.orders(total_amount, payment_method, status, order_type, discount_amount, client_order_id)
    values (v_total - p_discount_amount, p_payment_method, 'completed', p_order_type, p_discount_amount, p_client_order_id)
    returning id, order_number into v_order_id, v_number;

  for v_line in select l.*, input.position::integer as line_position
    from jsonb_array_elements(p_items) with ordinality as input(line, position)
    cross join lateral jsonb_to_record(input.line) as l(item_id uuid, quantity integer, unit_price numeric, modifiers jsonb)
    order by input.position loop
    v_modifiers := public.resolve_item_modifiers(v_line.item_id, coalesce(v_line.modifiers, '[]'::jsonb));
    select coalesce(sum((x->>'unit_price')::numeric * (x->>'quantity')::integer), 0)
      into v_extra from jsonb_array_elements(v_modifiers) x;
    select * into strict v_item from public.items where id = v_line.item_id;
    if v_item.stock_quantity is not null then
      update public.items set stock_quantity = stock_quantity - v_line.quantity
        where id = v_item.id and stock_quantity >= v_line.quantity;
      get diagnostics v_count = row_count;
      if v_count <> 1 then raise exception 'Stock update denied or insufficient'; end if;
    end if;
    insert into public.order_items(order_id, item_id, quantity, unit_price, subtotal, item_name, line_position, modifiers)
      values (v_order_id, v_item.id, v_line.quantity, v_item.price,
        v_line.quantity * v_item.price + v_extra, v_item.name, v_line.line_position, v_modifiers);
  end loop;
  return v_number;
end $$;

revoke all on function public.checkout_order(uuid, text, jsonb, text, numeric) from public;
grant execute on function public.checkout_order(uuid, text, jsonb, text, numeric) to anon, authenticated;
notify pgrst, 'reload schema';
commit;
