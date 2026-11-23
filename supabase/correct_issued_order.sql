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

-- Preserve the original server snapshot when an old extra has since been
-- hidden from the live menu. Newly selected extras use today's menu price.
create or replace function public.resolve_corrected_item_modifiers(
  p_order_id uuid, p_item_id uuid, p_modifiers jsonb
) returns jsonb language plpgsql security invoker set search_path=public as $$
declare
  v_input record; v_option public.item_modifiers%rowtype; v_old jsonb;
  v_result jsonb:='[]'::jsonb; v_entry jsonb;
begin
  if p_modifiers is null or jsonb_typeof(p_modifiers)<>'array' then raise exception 'Item extras must be an array'; end if;
  if exists (select 1 from jsonb_to_recordset(p_modifiers) as x(modifier_id uuid,quantity numeric)
    where modifier_id is null or quantity is null or quantity<=0 or quantity<>trunc(quantity) or quantity>100)
    then raise exception 'Invalid item extras'; end if;
  if (select count(*)<>count(distinct modifier_id) from jsonb_to_recordset(p_modifiers) as x(modifier_id uuid))
    then raise exception 'Duplicate item extras'; end if;
  for v_input in select * from jsonb_to_recordset(p_modifiers) as x(modifier_id uuid,quantity integer)
    order by modifier_id loop
    select * into v_option from public.item_modifiers
      where id=v_input.modifier_id and item_id=p_item_id and is_available for share;
    if found then
      v_entry:=jsonb_build_object('modifier_id',v_option.id,'name',v_option.name,
        'quantity',v_input.quantity,'unit_price',v_option.price);
    else
      select snapshot into v_old from public.order_items oi
        cross join lateral jsonb_array_elements(coalesce(oi.modifiers,'[]'::jsonb)) snapshot
        where oi.order_id=p_order_id and oi.item_id=p_item_id
          and snapshot->>'modifier_id'=v_input.modifier_id::text limit 1;
      if v_old is null then raise exception 'An extra is no longer available. Refresh the menu'; end if;
      v_entry:=jsonb_build_object('modifier_id',v_input.modifier_id,'name',v_old->>'name',
        'quantity',v_input.quantity,'unit_price',(v_old->>'unit_price')::numeric);
    end if;
    v_result:=v_result||jsonb_build_array(v_entry);
  end loop;
  return v_result;
end $$;
revoke all on function public.resolve_corrected_item_modifiers(uuid,uuid,jsonb) from public;
grant execute on function public.resolve_corrected_item_modifiers(uuid,uuid,jsonb) to authenticated;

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
  v_modifiers jsonb;
  v_extra numeric(10,2);
  v_resolved_items jsonb:='[]'::jsonb;
begin
  if p_order_id is null then raise exception 'Order ID required'; end if;
  if p_payment_method not in ('cash','card','transfer') or p_payment_method is null then raise exception 'Invalid payment method'; end if;
  if p_order_type not in ('takeaway','dining','party') or p_order_type is null then raise exception 'Invalid order type'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then raise exception 'Corrected bill cannot be empty'; end if;
  if exists (select 1 from jsonb_to_recordset(p_items) as l(item_id uuid,quantity numeric,unit_price numeric)
    where item_id is null or quantity is null or quantity <= 0 or quantity <> trunc(quantity)
      or quantity > 2147483647 or unit_price is null or unit_price < 0)
  then raise exception 'Invalid corrected lines'; end if;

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
    select * into v_item from public.items where id = v_line.item_id;
    if not found then raise exception 'Menu item not found or access denied'; end if;
    if v_item.stock_quantity is not null then
      select * into v_item from public.items where id = v_line.item_id for update;
      if not found then raise exception 'Tracked item stock access denied'; end if;
    end if;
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
  -- Add server-validated, current menu prices for each selected extra.
  for v_line in select input.line as raw_line,l.* from jsonb_array_elements(p_items) with ordinality as input(line,position)
    cross join lateral jsonb_to_record(input.line) as l(item_id uuid,quantity integer,unit_price numeric,modifiers jsonb)
    order by input.position loop
    v_modifiers:=public.resolve_corrected_item_modifiers(p_order_id,v_line.item_id,coalesce(v_line.modifiers,'[]'::jsonb));
    v_resolved_items:=v_resolved_items||jsonb_build_array(v_line.raw_line||jsonb_build_object('modifiers',v_modifiers));
    select coalesce(sum((x->>'unit_price')::numeric*(x->>'quantity')::integer),0)
      into v_extra from jsonb_array_elements(v_modifiers) x;
    v_total:=v_total+v_extra;
  end loop;
  if p_discount_amount is null or p_discount_amount < 0 or p_discount_amount > v_total
     or p_discount_amount <> round(p_discount_amount,2) then raise exception 'Invalid discount'; end if;

  insert into public.order_corrections(order_id,previous_receipt)
    values (p_order_id, public.get_order_receipt(p_order_id,null));
  delete from public.order_items where order_id = p_order_id;
  for v_line in select l.*, input.position::integer as line_position
    from jsonb_array_elements(v_resolved_items) with ordinality as input(line,position)
    cross join lateral jsonb_to_record(input.line) as l(item_id uuid,quantity integer,unit_price numeric,modifiers jsonb)
    order by position
  loop
    select * into v_item from public.items where id = v_line.item_id;
    v_modifiers:=coalesce(v_line.modifiers,'[]'::jsonb);
    select coalesce(sum((x->>'unit_price')::numeric*(x->>'quantity')::integer),0)
      into v_extra from jsonb_array_elements(v_modifiers) x;
    insert into public.order_items(order_id,item_id,quantity,unit_price,subtotal,item_name,line_position,modifiers)
      values (p_order_id,v_item.id,v_line.quantity,v_item.price,v_line.quantity*v_item.price+v_extra,v_item.name,v_line.line_position,v_modifiers);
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
