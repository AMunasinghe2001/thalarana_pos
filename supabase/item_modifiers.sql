-- Optional, priced extras (for example extra cheese or a meat portion).
-- Apply after checkout_order.sql; then apply the updated order_history.sql and
-- correct_issued_order.sql. This migration is local until run in Supabase SQL Editor.
begin;

create table if not exists public.item_modifiers (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.items(id) on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 60),
  price numeric(10,2) not null check (price >= 0),
  is_available boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists item_modifiers_item_available_idx
  on public.item_modifiers(item_id, is_available, sort_order, name);
alter table public.item_modifiers enable row level security;

drop policy if exists item_modifiers_read_available on public.item_modifiers;
create policy item_modifiers_read_available on public.item_modifiers
  for select to anon, authenticated using (is_available);
drop policy if exists item_modifiers_admin_manage on public.item_modifiers;
create policy item_modifiers_admin_manage on public.item_modifiers
  for all to authenticated using (true) with check (true);
grant select on public.item_modifiers to anon, authenticated;
grant insert, update, delete on public.item_modifiers to authenticated;

alter table public.order_items add column if not exists modifiers jsonb not null default '[]'::jsonb;
alter table public.order_items drop constraint if exists order_items_modifiers_array_check;
alter table public.order_items add constraint order_items_modifiers_array_check
  check (jsonb_typeof(modifiers) = 'array');

-- Validate option IDs against the selected menu item and return server-priced
-- receipt snapshots. Client-supplied names and prices are never trusted.
create or replace function public.resolve_item_modifiers(p_item_id uuid, p_modifiers jsonb)
returns jsonb language plpgsql security invoker set search_path = public as $$
declare v_result jsonb; v_locked_id uuid;
begin
  if p_modifiers is null or jsonb_typeof(p_modifiers) <> 'array' then
    raise exception 'Item extras must be an array';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(p_modifiers) as x(modifier_id uuid, quantity numeric)
    where x.modifier_id is null or x.quantity is null or x.quantity <= 0
      or x.quantity <> trunc(x.quantity) or x.quantity > 100
  ) then raise exception 'Invalid item extras'; end if;
  if (select count(*) <> count(distinct x.modifier_id)
      from jsonb_to_recordset(p_modifiers) as x(modifier_id uuid)) then
    raise exception 'Duplicate item extras';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(p_modifiers) as x(modifier_id uuid, quantity integer)
    left join public.item_modifiers m on m.id=x.modifier_id and m.item_id=p_item_id and m.is_available
    where m.id is null
  ) then raise exception 'An extra is no longer available. Refresh the menu'; end if;
  -- Keep option prices/names stable through the checkout transaction so the
  -- validated total and the stored receipt snapshot cannot diverge.
  for v_locked_id in select m.id from jsonb_to_recordset(p_modifiers)
    as x(modifier_id uuid, quantity integer)
    join public.item_modifiers m on m.id=x.modifier_id and m.item_id=p_item_id
    order by m.id for share of m
  loop
    null;
  end loop;
  select coalesce(jsonb_agg(jsonb_build_object(
      'modifier_id',m.id,'name',m.name,'quantity',x.quantity,'unit_price',m.price
    ) order by m.sort_order,m.name), '[]'::jsonb)
    into v_result
    from jsonb_to_recordset(p_modifiers) as x(modifier_id uuid, quantity integer)
    join public.item_modifiers m on m.id=x.modifier_id and m.item_id=p_item_id and m.is_available;
  return v_result;
end $$;
revoke all on function public.resolve_item_modifiers(uuid,jsonb) from public;
grant execute on function public.resolve_item_modifiers(uuid,jsonb) to anon, authenticated;

drop function if exists public.checkout_order(text,jsonb,text,numeric);
create or replace function public.checkout_order(
  p_payment_method text, p_items jsonb,
  p_order_type text default 'takeaway', p_discount_amount numeric default 0
) returns integer language plpgsql security invoker set search_path = public as $$
declare
  v_order_id uuid; v_number integer; v_total numeric(10,2):=0;
  v_line record; v_item public.items%rowtype; v_count integer;
  v_modifiers jsonb; v_extra numeric(10,2);
begin
  if p_order_type not in ('takeaway','dining','party') or p_order_type is null then raise exception 'Invalid order type'; end if;
  if p_payment_method not in ('cash','card','transfer') or p_payment_method is null then raise exception 'Invalid payment method'; end if;
  if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 then raise exception 'Cart is empty'; end if;
  if exists (select 1 from jsonb_to_recordset(p_items) as l(item_id uuid,quantity numeric,unit_price numeric)
    where item_id is null or quantity is null or quantity<=0 or quantity<>trunc(quantity) or quantity>2147483647 or unit_price is null or unit_price<0)
    then raise exception 'Invalid order lines'; end if;

  -- Lock each stock row once, in a stable order; validate the aggregate quantity
  -- across separate lines for the same item (different extra selections).
  for v_line in select item_id from jsonb_to_recordset(p_items) as l(item_id uuid)
    group by item_id order by item_id loop
    select * into v_item from public.items where id=v_line.item_id;
    if not found then raise exception 'Item not found or access denied'; end if;
    if v_item.stock_quantity is not null then
      select * into v_item from public.items where id=v_line.item_id for update;
      if not found then raise exception 'Tracked item stock access denied'; end if;
    end if;
    if v_item.is_available is not true then raise exception 'Item % is unavailable',v_item.name; end if;
    if v_item.price is null or v_item.price<0 then raise exception 'Invalid menu price'; end if;
    if exists (select 1 from jsonb_to_recordset(p_items) as l(item_id uuid,unit_price numeric)
      where l.item_id=v_item.id and l.unit_price<>v_item.price) then raise exception 'Price changed for %. Refresh the menu',v_item.name; end if;
    if v_item.stock_quantity is not null and v_item.stock_quantity <
      (select sum(l.quantity)::integer from jsonb_to_recordset(p_items) as l(item_id uuid,quantity integer) where l.item_id=v_item.id)
      then raise exception 'Insufficient stock for %: % remaining',v_item.name,v_item.stock_quantity; end if;
  end loop;

  for v_line in select l.* from jsonb_array_elements(p_items) with ordinality as input(line,position)
    cross join lateral jsonb_to_record(input.line) as l(item_id uuid,quantity integer,unit_price numeric,modifiers jsonb)
    order by input.position loop
    v_modifiers:=public.resolve_item_modifiers(v_line.item_id,coalesce(v_line.modifiers,'[]'::jsonb));
    select coalesce(sum((x->>'unit_price')::numeric*(x->>'quantity')::integer),0) into v_extra from jsonb_array_elements(v_modifiers) x;
    select * into strict v_item from public.items where id=v_line.item_id;
    v_total:=v_total + v_item.price*v_line.quantity + v_extra;
  end loop;
  if p_discount_amount is null or p_discount_amount<0 or p_discount_amount>v_total or p_discount_amount<>round(p_discount_amount,2)
    then raise exception 'Invalid discount'; end if;
  insert into public.orders(total_amount,payment_method,status,order_type,discount_amount)
    values(v_total-p_discount_amount,p_payment_method,'completed',p_order_type,p_discount_amount)
    returning id,order_number into v_order_id,v_number;

  for v_line in select l.*,input.position::integer as line_position from jsonb_array_elements(p_items) with ordinality as input(line,position)
    cross join lateral jsonb_to_record(input.line) as l(item_id uuid,quantity integer,unit_price numeric,modifiers jsonb)
    order by input.position loop
    v_modifiers:=public.resolve_item_modifiers(v_line.item_id,coalesce(v_line.modifiers,'[]'::jsonb));
    select coalesce(sum((x->>'unit_price')::numeric*(x->>'quantity')::integer),0) into v_extra from jsonb_array_elements(v_modifiers) x;
    select * into strict v_item from public.items where id=v_line.item_id;
    if v_item.stock_quantity is not null then
      update public.items set stock_quantity=stock_quantity-v_line.quantity where id=v_item.id and stock_quantity>=v_line.quantity;
      get diagnostics v_count=row_count; if v_count<>1 then raise exception 'Stock update denied or insufficient'; end if;
    end if;
    insert into public.order_items(order_id,item_id,quantity,unit_price,subtotal,item_name,line_position,modifiers)
      values(v_order_id,v_item.id,v_line.quantity,v_item.price,v_line.quantity*v_item.price+v_extra,v_item.name,v_line.line_position,v_modifiers);
  end loop;
  return v_number;
end $$;
revoke all on function public.checkout_order(text,jsonb,text,numeric) from public;
grant execute on function public.checkout_order(text,jsonb,text,numeric) to anon, authenticated;
notify pgrst,'reload schema';
commit;
