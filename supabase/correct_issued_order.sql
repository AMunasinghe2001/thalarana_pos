-- Apply after checkout_order.sql and order_history.sql. Test with a non-production order first.
begin;
create table if not exists public.order_corrections (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id),
  previous_receipt jsonb not null,
  corrected_at timestamptz not null default now()
);
alter table public.order_corrections enable row level security;
drop policy if exists order_corrections_insert_staff on public.order_corrections;
create policy order_corrections_insert_staff on public.order_corrections
  for insert to authenticated with check (true);
grant insert on public.order_corrections to authenticated;

create or replace function public.correct_issued_order(
  p_order_id uuid, p_items jsonb, p_payment_method text,
  p_order_type text, p_discount_amount numeric default 0
) returns integer language plpgsql security invoker set search_path = public as $$
declare
  v_order public.orders%rowtype;
  v_item public.items%rowtype;
  v_line record;
  v_old integer;
  v_new integer;
  v_total numeric(10,2) := 0;
  v_count integer;
begin
  if p_order_id is null then raise exception 'Order ID required'; end if;
  if p_payment_method not in ('cash','card','transfer') or p_payment_method is null then raise exception 'Invalid payment method'; end if;
  if p_order_type not in ('takeaway','dining','party') or p_order_type is null then raise exception 'Invalid order type'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then raise exception 'Corrected bill cannot be empty'; end if;
  if exists (select 1 from jsonb_to_recordset(p_items) as l(item_id uuid,quantity numeric,unit_price numeric)
    where item_id is null or quantity is null or quantity <= 0 or quantity <> trunc(quantity)
      or quantity > 2147483647 or unit_price is null or unit_price < 0)
    or (select count(*) <> count(distinct item_id) from jsonb_to_recordset(p_items) as l(item_id uuid))
  then raise exception 'Invalid or duplicate corrected lines'; end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found or v_order.status <> 'completed' then raise exception 'Completed order not found or access denied'; end if;
  -- Lock all affected items in a deterministic order. Old stock is restored only
  -- as part of the same transaction that reserves stock for the corrected bill.
  for v_line in
    select distinct item_id from (
      select item_id from public.order_items where order_id = p_order_id
      union all
      select item_id from jsonb_to_recordset(p_items) as l(item_id uuid)
    ) affected order by item_id
  loop
    select * into v_item from public.items where id = v_line.item_id for update;
    if not found then raise exception 'Menu item not found or access denied'; end if;
    select coalesce(sum(quantity),0)::integer into v_old from public.order_items
      where order_id = p_order_id and item_id = v_item.id;
    select coalesce(sum(quantity),0)::integer into v_new from jsonb_to_recordset(p_items)
      as l(item_id uuid,quantity integer) where item_id = v_item.id;
    if v_new > 0 and (v_item.is_available is not true or v_item.price is null or v_item.price < 0) then
      raise exception 'Item % is unavailable', v_item.name;
    end if;
    if v_new > 0 and exists (select 1 from jsonb_to_recordset(p_items)
      as l(item_id uuid,quantity integer,unit_price numeric)
      where item_id = v_item.id and unit_price <> v_item.price) then
      raise exception 'Price changed for %. Refresh menu', v_item.name;
    end if;
    if v_item.stock_quantity is not null then
      if v_item.stock_quantity + v_old < v_new then raise exception 'Insufficient stock for %', v_item.name; end if;
      update public.items set stock_quantity = stock_quantity + v_old - v_new where id = v_item.id;
      get diagnostics v_count = row_count;
      if v_count <> 1 then raise exception 'Stock update denied'; end if;
    end if;
    if v_new > 0 then v_total := v_total + v_item.price * v_new; end if;
  end loop;
  if p_discount_amount is null or p_discount_amount < 0 or p_discount_amount > v_total
     or p_discount_amount <> round(p_discount_amount,2) then raise exception 'Invalid discount'; end if;

  insert into public.order_corrections(order_id,previous_receipt)
    values (p_order_id, public.get_order_receipt(p_order_id,null));
  delete from public.order_items where order_id = p_order_id;
  for v_line in select l.*, position::integer as line_position
    from jsonb_array_elements(p_items) with ordinality as input(line,position)
    cross join lateral jsonb_to_record(input.line) as l(item_id uuid,quantity integer,unit_price numeric)
    order by position
  loop
    select * into v_item from public.items where id = v_line.item_id;
    insert into public.order_items(order_id,item_id,quantity,unit_price,subtotal,item_name,line_position)
      values (p_order_id,v_item.id,v_line.quantity,v_item.price,v_line.quantity*v_item.price,v_item.name,v_line.line_position);
  end loop;
  update public.orders set total_amount = v_total-p_discount_amount,
    discount_amount = p_discount_amount, payment_method = p_payment_method, order_type = p_order_type
    where id = p_order_id;
  get diagnostics v_count = row_count;
  if v_count <> 1 then raise exception 'Order update denied'; end if;
  return v_order.order_number;
end $$;
revoke all on function public.correct_issued_order(uuid,jsonb,text,text,numeric) from public, anon;
grant execute on function public.correct_issued_order(uuid,jsonb,text,text,numeric) to authenticated;
-- Existing grants/RLS apply. The caller needs UPDATE on orders/items,
-- DELETE+INSERT on order_items, and INSERT on order_corrections. Grant
-- matching authenticated table permissions/policies for the staff role.
notify pgrst, 'reload schema';
commit;
