-- Apply after checkout/order history/correction/void migrations.
-- One sellable item (for example a cigarette packet) can consume multiple
-- units from another directly tracked base item (cigarette single).
begin;

alter table public.items
  add column if not exists stock_source_item_id uuid
    references public.items(id) on delete restrict;
alter table public.items
  add column if not exists stock_units_per_sale integer not null default 1;
alter table public.items
  drop constraint if exists items_shared_stock_shape_check;
alter table public.items
  add constraint items_shared_stock_shape_check check (
    stock_units_per_sale > 0
    and stock_units_per_sale <= 1000000
    and (stock_source_item_id is null or stock_quantity is null)
    and stock_source_item_id is distinct from id
  );
create index if not exists items_stock_source_idx
  on public.items(stock_source_item_id)
  where stock_source_item_id is not null;

create or replace function public.validate_item_stock_source()
returns trigger language plpgsql security invoker set search_path=public as $$
declare
  v_source_stock integer;
  v_source_parent uuid;
begin
  if new.stock_source_item_id is null then
    new.stock_units_per_sale := 1;
    return new;
  end if;
  select stock_quantity, stock_source_item_id
    into v_source_stock, v_source_parent
  from public.items
  where id = new.stock_source_item_id;
  if not found or v_source_stock is null or v_source_parent is not null then
    raise exception 'Choose a directly tracked base stock item';
  end if;
  if new.stock_quantity is not null then
    raise exception 'A shared-stock sales item cannot keep a second stock balance';
  end if;
  return new;
end $$;

drop trigger if exists validate_item_stock_source on public.items;
create trigger validate_item_stock_source
before insert or update of stock_source_item_id, stock_units_per_sale,
  stock_quantity on public.items
for each row execute function public.validate_item_stock_source();

alter table public.order_items
  add column if not exists stock_source_item_id uuid
    references public.items(id) on delete restrict;
alter table public.order_items
  add column if not exists stock_units_consumed integer;
alter table public.order_items
  drop constraint if exists order_items_stock_snapshot_check;
alter table public.order_items
  add constraint order_items_stock_snapshot_check check (
    (stock_source_item_id is null and stock_units_consumed is null)
    or (stock_source_item_id is not null and stock_units_consumed > 0)
  );

create or replace function public.consume_shared_item_stock()
returns trigger language plpgsql security invoker set search_path=public as $$
declare
  v_source uuid;
  v_units integer;
  v_count integer;
begin
  select stock_source_item_id, stock_units_per_sale
    into v_source, v_units
  from public.items
  where id = new.item_id;
  if v_source is null then return new; end if;
  if new.quantity <= 0 or new.quantity::bigint * v_units > 2147483647 then
    raise exception 'Shared stock quantity is outside the supported range';
  end if;
  new.stock_source_item_id := v_source;
  new.stock_units_consumed := new.quantity * v_units;
  update public.items
    set stock_quantity = stock_quantity - new.stock_units_consumed
    where id = v_source
      and stock_quantity is not null
      and stock_quantity >= new.stock_units_consumed;
  get diagnostics v_count = row_count;
  if v_count <> 1 then
    raise exception 'Insufficient shared base stock for %', new.item_name;
  end if;
  return new;
end $$;

create or replace function public.restore_shared_item_stock()
returns trigger language plpgsql security invoker set search_path=public as $$
declare
  v_count integer;
begin
  if old.stock_source_item_id is null or old.stock_units_consumed is null then
    return old;
  end if;
  update public.items
    set stock_quantity = stock_quantity + old.stock_units_consumed
    where id = old.stock_source_item_id
      and stock_quantity is not null
      and stock_quantity <= 2147483647 - old.stock_units_consumed;
  get diagnostics v_count = row_count;
  if v_count <> 1 then
    raise exception 'Shared stock could not be restored';
  end if;
  return old;
end $$;

drop trigger if exists consume_shared_item_stock on public.order_items;
create trigger consume_shared_item_stock
before insert on public.order_items
for each row execute function public.consume_shared_item_stock();
drop trigger if exists restore_shared_item_stock on public.order_items;
create trigger restore_shared_item_stock
after delete on public.order_items
for each row execute function public.restore_shared_item_stock();

-- Replace void handling so both ordinary tracked items and shared packet/box
-- sales restore the correct base stock when staff explicitly request restock.
create or replace function public.void_issued_order(
  p_order_id uuid,
  p_reason text,
  p_restock_tracked_stock boolean default false
) returns integer language plpgsql security invoker set search_path=public as $$
declare
  v_order public.orders%rowtype;
  v_line record;
  v_count integer;
  v_stock integer;
  v_item_name text;
  v_restocked jsonb := '[]'::jsonb;
begin
  if p_order_id is null or length(trim(coalesce(p_reason,''))) not between 3 and 240 then
    raise exception 'Enter a cancellation reason between 3 and 240 characters';
  end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.status <> 'completed' then
    raise exception 'Completed bill not found, already voided, or access denied';
  end if;

  if p_restock_tracked_stock then
    for v_line in
      select coalesce(oi.stock_source_item_id,
               case when sold.stock_quantity is not null then sold.id end) as source_id,
             sum(coalesce(oi.stock_units_consumed, oi.quantity))::bigint as quantity
      from public.order_items oi
      join public.items sold on sold.id=oi.item_id
      where oi.order_id=p_order_id
        and (oi.stock_source_item_id is not null or sold.stock_quantity is not null)
      group by coalesce(oi.stock_source_item_id,
               case when sold.stock_quantity is not null then sold.id end)
      order by source_id
    loop
      select stock_quantity,name into v_stock,v_item_name
        from public.items
        where id=v_line.source_id and stock_quantity is not null for update;
      if not found then raise exception 'Tracked base stock disappeared during void'; end if;
      if v_stock::bigint + v_line.quantity > 2147483647 then
        raise exception 'Restocking % would exceed the supported stock limit',v_item_name;
      end if;
      update public.items set stock_quantity=v_stock+v_line.quantity
        where id=v_line.source_id and stock_quantity=v_stock;
      get diagnostics v_count=row_count;
      if v_count <> 1 then raise exception 'Tracked stock could not be restored'; end if;
      v_restocked:=v_restocked||jsonb_build_array(jsonb_build_object(
        'item_id',v_line.source_id,'item_name',v_item_name,
        'quantity',v_line.quantity,'stock_before',v_stock,
        'stock_after',v_stock+v_line.quantity));
    end loop;
  end if;

  insert into public.order_voids(order_id,receipt_snapshot,reason,
    tracked_stock_restocked,restocked_stock)
  values (p_order_id,public.get_order_receipt(p_order_id,null),trim(p_reason),
    jsonb_array_length(v_restocked)>0,v_restocked);
  update public.orders set status='voided'
    where id=p_order_id and status='completed';
  get diagnostics v_count=row_count;
  if v_count <> 1 then raise exception 'Bill could not be voided'; end if;
  return v_order.order_number;
end $$;

revoke all on function public.void_issued_order(uuid,text,boolean)
  from public, anon;
grant execute on function public.void_issued_order(uuid,text,boolean)
  to authenticated;

notify pgrst, 'reload schema';
commit;
