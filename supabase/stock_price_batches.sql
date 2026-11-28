-- Apply after inventory.sql, offline_order_sync.sql, item_modifiers.sql,
-- party_item_surcharges.sql, cash_tender.sql and shared_item_stock.sql.
-- Directly tracked packaged goods retain FIFO selling-price batches. Existing
-- stock is seeded as the oldest batch at the item's current selling price.
begin;

create table if not exists public.item_stock_price_batches (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.items(id) on delete restrict,
  received_quantity integer not null check (received_quantity > 0),
  remaining_quantity integer not null check (
    remaining_quantity >= 0 and remaining_quantity <= received_quantity
  ),
  selling_price numeric(10,2) not null check (
    selling_price >= 0 and selling_price <= 99999999.99
  ),
  received_at timestamptz not null default now()
);
alter table public.item_stock_price_batches
  add column if not exists supplier_purchase_item_id uuid
    references public.supplier_purchase_items(id) on delete restrict;
alter table public.item_stock_price_batches
  add column if not exists supplier_source_inferred boolean not null default false;
create index if not exists item_stock_price_batches_supplier_purchase_idx
  on public.item_stock_price_batches(supplier_purchase_item_id)
  where supplier_purchase_item_id is not null;
create index if not exists item_stock_price_batches_fifo_idx
  on public.item_stock_price_batches(item_id, received_at, id)
  where remaining_quantity > 0;

alter table public.item_stock_price_batches enable row level security;
drop policy if exists item_stock_price_batches_read on public.item_stock_price_batches;
create policy item_stock_price_batches_read on public.item_stock_price_batches
  for select to anon, authenticated using (true);
drop policy if exists item_stock_price_batches_insert_dev on public.item_stock_price_batches;
create policy item_stock_price_batches_insert_dev on public.item_stock_price_batches
  for insert to anon, authenticated with check (true);
drop policy if exists item_stock_price_batches_update_dev on public.item_stock_price_batches;
create policy item_stock_price_batches_update_dev on public.item_stock_price_batches
  for update to anon, authenticated using (true) with check (true);
grant select, insert, update on public.item_stock_price_batches to anon, authenticated;

insert into public.item_stock_price_batches(
  item_id, received_quantity, remaining_quantity, selling_price, received_at
)
select i.id, i.stock_quantity, i.stock_quantity, i.price, '1970-01-01'::timestamptz
from public.items i
where i.stock_quantity is not null and i.stock_quantity > 0
  and i.stock_source_item_id is null
  and not exists (
    select 1 from public.item_stock_price_batches b where b.item_id=i.id
  );

alter table public.order_items
  add column if not exists stock_price_batch_id uuid
    references public.item_stock_price_batches(id) on delete restrict;
create index if not exists order_items_stock_price_batch_idx
  on public.order_items(stock_price_batch_id)
  where stock_price_batch_id is not null;

create or replace function public.refresh_item_fifo_price(p_item_id uuid)
returns void language plpgsql security invoker set search_path=public as $$
declare v_price numeric(10,2);
begin
  select selling_price into v_price
  from public.item_stock_price_batches
  where item_id=p_item_id and remaining_quantity>0
  order by received_at,id limit 1;
  if found then update public.items set price=v_price where id=p_item_id; end if;
end $$;

create or replace function public.add_item_stock(p_item_id uuid,p_quantity integer)
returns integer language plpgsql security invoker set search_path=public as $$
declare v_stock integer; v_price numeric(10,2); v_count integer;
begin
  if p_item_id is null or p_quantity is null or p_quantity<=0 then
    raise exception 'Select an item and enter a positive stock quantity';
  end if;
  select stock_quantity,price into v_stock,v_price from public.items
    where id=p_item_id and stock_source_item_id is null for update;
  if not found then raise exception 'Item not found or stock access denied'; end if;
  if v_stock is null then raise exception 'Stock is not tracked for this item'; end if;
  update public.items set stock_quantity=stock_quantity+p_quantity
    where id=p_item_id and stock_quantity is not null returning stock_quantity into v_stock;
  get diagnostics v_count=row_count;
  if v_count<>1 then raise exception 'Stock update denied'; end if;
  insert into public.item_stock_price_batches(
    item_id,received_quantity,remaining_quantity,selling_price
  ) values(p_item_id,p_quantity,p_quantity,v_price);
  return v_stock;
end $$;

create or replace function public.add_item_stock_with_price(
  p_item_id uuid,p_quantity integer,p_new_price numeric
) returns integer language plpgsql security invoker set search_path=public as $$
declare v_stock integer; v_count integer;
begin
  if p_item_id is null or p_quantity is null or p_quantity<=0 then
    raise exception 'Select an item and enter a positive stock quantity';
  end if;
  if p_new_price is null or p_new_price<0 or p_new_price>99999999.99
     or p_new_price<>round(p_new_price,2) then
    raise exception 'Enter a valid new selling price';
  end if;
  select stock_quantity into v_stock from public.items
    where id=p_item_id and stock_source_item_id is null for update;
  if not found then raise exception 'Item not found or stock access denied'; end if;
  if v_stock is null then raise exception 'Stock is not tracked for this item'; end if;
  update public.items set
      stock_quantity=stock_quantity+p_quantity,
      price=case when stock_quantity=0 then p_new_price else price end
    where id=p_item_id and stock_quantity is not null
    returning stock_quantity into v_stock;
  get diagnostics v_count=row_count;
  if v_count<>1 then raise exception 'Stock and price batch update denied'; end if;
  insert into public.item_stock_price_batches(
    item_id,received_quantity,remaining_quantity,selling_price
  ) values(p_item_id,p_quantity,p_quantity,p_new_price);
  return v_stock;
end $$;

create or replace function public.consume_order_item_price_batch()
returns trigger language plpgsql security invoker set search_path=public as $$
declare
  v_item public.items%rowtype; v_order_type text; v_batch uuid;
  v_price numeric(10,2); v_count integer;
begin
  select * into v_item from public.items where id=new.item_id;
  if not found or v_item.stock_quantity is null or v_item.stock_source_item_id is not null then
    return new;
  end if;
  select order_type into v_order_type from public.orders where id=new.order_id;
  v_price:=new.unit_price-case when v_order_type='party' then v_item.party_surcharge else 0 end;
  v_batch:=new.stock_price_batch_id;
  if v_batch is null then
    select id into v_batch from public.item_stock_price_batches
    where item_id=new.item_id and remaining_quantity>=new.quantity
      and selling_price=v_price
    order by received_at,id limit 1 for update;
  else
    perform 1 from public.item_stock_price_batches
      where id=v_batch and item_id=new.item_id and selling_price=v_price for update;
    if not found then raise exception 'Stock price batch changed. Refresh the menu'; end if;
  end if;
  if v_batch is null then raise exception 'No stock batch is available at this printed price'; end if;
  update public.item_stock_price_batches
    set remaining_quantity=remaining_quantity-new.quantity
    where id=v_batch and remaining_quantity>=new.quantity;
  get diagnostics v_count=row_count;
  if v_count<>1 then raise exception 'Insufficient stock in the selected price batch'; end if;
  new.stock_price_batch_id:=v_batch;
  return new;
end $$;

create or replace function public.after_consume_order_item_price_batch()
returns trigger language plpgsql security invoker set search_path=public as $$
begin
  if new.stock_price_batch_id is not null then
    perform public.refresh_item_fifo_price(new.item_id);
  end if;
  return new;
end $$;

create or replace function public.restore_order_item_price_batch()
returns trigger language plpgsql security invoker set search_path=public as $$
begin
  if old.stock_price_batch_id is null then return old; end if;
  update public.item_stock_price_batches
    set remaining_quantity=remaining_quantity+old.quantity
    where id=old.stock_price_batch_id
      and remaining_quantity<=received_quantity-old.quantity;
  if not found then raise exception 'Stock price batch could not be restored'; end if;
  perform public.refresh_item_fifo_price(old.item_id);
  return old;
end $$;

drop trigger if exists consume_order_item_price_batch on public.order_items;
create trigger consume_order_item_price_batch before insert on public.order_items
for each row execute function public.consume_order_item_price_batch();
drop trigger if exists after_consume_order_item_price_batch on public.order_items;
create trigger after_consume_order_item_price_batch after insert on public.order_items
for each row execute function public.after_consume_order_item_price_batch();
drop trigger if exists restore_order_item_price_batch on public.order_items;
create trigger restore_order_item_price_batch after delete on public.order_items
for each row execute function public.restore_order_item_price_batch();

drop function if exists public.checkout_order(uuid,text,jsonb,text,numeric);
create function public.checkout_order(
  p_client_order_id uuid,p_payment_method text,p_items jsonb,
  p_order_type text default 'takeaway',p_discount_amount numeric default 0
) returns integer language plpgsql security invoker set search_path=public as $$
declare
  v_order_id uuid; v_number integer; v_total numeric(10,2):=0;
  v_line record; v_item public.items%rowtype; v_batch record;
  v_count integer; v_modifiers jsonb; v_extra numeric(10,2);
begin
  if p_client_order_id is null then raise exception 'Client order ID is required'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_client_order_id::text,0));
  select order_number into v_number from public.orders where client_order_id=p_client_order_id;
  if found then return v_number; end if;
  if p_order_type is null or p_order_type not in ('takeaway','dining','party') then raise exception 'Invalid order type'; end if;
  if p_payment_method is null or p_payment_method not in ('cash','card','transfer') then raise exception 'Invalid payment method'; end if;
  if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 then raise exception 'Cart is empty'; end if;
  if exists(select 1 from jsonb_to_recordset(p_items) l(item_id uuid,quantity numeric,unit_price numeric)
    where item_id is null or quantity is null or quantity<=0 or quantity<>trunc(quantity)
      or quantity>2147483647 or unit_price is null or unit_price<0)
    then raise exception 'Invalid order lines'; end if;

  for v_line in select item_id from jsonb_to_recordset(p_items) l(item_id uuid)
    group by item_id order by item_id loop
    select * into v_item from public.items where id=v_line.item_id;
    if not found then raise exception 'Item not found or access denied'; end if;
    if v_item.stock_quantity is not null then
      select * into v_item from public.items where id=v_line.item_id for update;
    end if;
    if v_item.is_available is not true then raise exception 'Item % is unavailable',v_item.name; end if;
    if v_item.stock_quantity is not null and v_item.stock_quantity <
      (select sum(quantity)::integer from jsonb_to_recordset(p_items) l(item_id uuid,quantity integer) where item_id=v_item.id)
      then raise exception 'Insufficient stock for %',v_item.name; end if;
  end loop;

  for v_line in select stock_batch_id from jsonb_to_recordset(p_items)
    l(stock_batch_id uuid) where stock_batch_id is not null
    group by stock_batch_id order by stock_batch_id loop
    select * into v_batch from public.item_stock_price_batches
      where id=v_line.stock_batch_id for update;
    if not found then raise exception 'Stock price batch no longer exists'; end if;
    if v_batch.remaining_quantity < (select sum(quantity)::integer
      from jsonb_to_recordset(p_items) l(stock_batch_id uuid,quantity integer)
      where stock_batch_id=v_batch.id) then
      raise exception 'Insufficient stock at the selected printed price';
    end if;
  end loop;

  for v_line in select l.*,input.position::integer line_position
    from jsonb_array_elements(p_items) with ordinality input(line,position)
    cross join lateral jsonb_to_record(input.line)
      l(item_id uuid,quantity integer,unit_price numeric,party_surcharge numeric,
        modifiers jsonb,stock_batch_id uuid)
    order by input.position loop
    select * into strict v_item from public.items where id=v_line.item_id;
    if v_item.stock_quantity is not null and v_item.stock_source_item_id is null then
      select * into v_batch from public.item_stock_price_batches
        where id=v_line.stock_batch_id and item_id=v_item.id;
      if not found or v_batch.selling_price<>v_line.unit_price then
        raise exception 'Printed price batch changed for %. Refresh the menu',v_item.name;
      end if;
    elsif v_line.stock_batch_id is not null or v_line.unit_price<>v_item.price then
      raise exception 'Price changed for %. Refresh the menu',v_item.name;
    end if;
    if p_order_type='party' and v_line.party_surcharge is not null
       and v_line.party_surcharge<>v_item.party_surcharge then
      raise exception 'Party surcharge changed. Refresh the menu and bill';
    end if;
    v_modifiers:=public.resolve_item_modifiers(v_item.id,coalesce(v_line.modifiers,'[]'::jsonb));
    select coalesce(sum((x->>'unit_price')::numeric*(x->>'quantity')::integer),0)
      into v_extra from jsonb_array_elements(v_modifiers)x;
    v_total:=v_total+(v_line.unit_price+case when p_order_type='party' then v_item.party_surcharge else 0 end)*v_line.quantity+v_extra;
  end loop;
  if p_discount_amount is null or p_discount_amount<0 or p_discount_amount>v_total
     or p_discount_amount<>round(p_discount_amount,2) then raise exception 'Invalid discount'; end if;
  insert into public.orders(total_amount,payment_method,status,order_type,discount_amount,client_order_id)
    values(v_total-p_discount_amount,p_payment_method,'completed',p_order_type,p_discount_amount,p_client_order_id)
    returning id,order_number into v_order_id,v_number;

  for v_line in select l.*,input.position::integer line_position
    from jsonb_array_elements(p_items) with ordinality input(line,position)
    cross join lateral jsonb_to_record(input.line)
      l(item_id uuid,quantity integer,unit_price numeric,party_surcharge numeric,
        modifiers jsonb,stock_batch_id uuid)
    order by input.position loop
    select * into strict v_item from public.items where id=v_line.item_id;
    if p_order_type='party' and v_line.party_surcharge is not null
       and v_line.party_surcharge<>v_item.party_surcharge then
      raise exception 'Party surcharge changed. Refresh the menu and bill';
    end if;
    v_modifiers:=public.resolve_item_modifiers(v_item.id,coalesce(v_line.modifiers,'[]'::jsonb));
    select coalesce(sum((x->>'unit_price')::numeric*(x->>'quantity')::integer),0)
      into v_extra from jsonb_array_elements(v_modifiers)x;
    if v_item.stock_quantity is not null then
      update public.items set stock_quantity=stock_quantity-v_line.quantity
        where id=v_item.id and stock_quantity>=v_line.quantity;
      get diagnostics v_count=row_count;
      if v_count<>1 then raise exception 'Stock update denied or insufficient'; end if;
    end if;
    insert into public.order_items(order_id,item_id,quantity,unit_price,subtotal,
      item_name,line_position,modifiers,stock_price_batch_id)
    values(v_order_id,v_item.id,v_line.quantity,
      v_line.unit_price+case when p_order_type='party' then v_item.party_surcharge else 0 end,
      v_line.quantity*(v_line.unit_price+case when p_order_type='party' then v_item.party_surcharge else 0 end)+v_extra,
      v_item.name,v_line.line_position,v_modifiers,v_line.stock_batch_id);
  end loop;
  return v_number;
end $$;
revoke all on function public.checkout_order(uuid,text,jsonb,text,numeric) from public;
grant execute on function public.checkout_order(uuid,text,jsonb,text,numeric) to anon,authenticated;

create or replace function public.get_order_receipt(
  p_order_id uuid default null,p_order_number integer default null
) returns jsonb language plpgsql security invoker set search_path=public as $$
declare v_order public.orders%rowtype; v_lines jsonb;
begin
  if (p_order_id is null)=(p_order_number is null) then
    raise exception 'Supply either order ID or order number';
  end if;
  begin
    select * into strict v_order from public.orders where status='completed'
      and ((p_order_id is not null and id=p_order_id)
        or (p_order_number is not null and order_number=p_order_number));
  exception when no_data_found then raise exception 'Order not found or access denied';
    when too_many_rows then raise exception 'Ambiguous order number'; end;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',l.id,'item_id',l.item_id,'stock_batch_id',l.stock_price_batch_id,
    'name',coalesce(l.item_name,i.name,'[Item unavailable]'),
    'name_is_snapshot',l.item_name is not null,'quantity',l.quantity,
    'unit_price_cents',round(l.unit_price*100)::bigint,
    'subtotal_cents',round(l.subtotal*100)::bigint,
    'modifiers',coalesce(l.modifiers,'[]'::jsonb)
  ) order by l.line_position nulls last,l.id),'[]'::jsonb) into v_lines
  from public.order_items l left join public.items i on i.id=l.item_id
  where l.order_id=v_order.id;
  return jsonb_build_object('id',v_order.id,'order_number',v_order.order_number,
    'created_at',v_order.created_at,'order_type',v_order.order_type,
    'payment_method',v_order.payment_method,
    'total_cents',round(v_order.total_amount*100)::bigint,
    'discount_cents',round(v_order.discount_amount*100)::bigint,
    'cash_received_cents',v_order.cash_received_cents,'lines',v_lines);
end $$;

drop function if exists public.correct_issued_order(uuid,jsonb,text,text,numeric);
create function public.correct_issued_order(
  p_order_id uuid,p_items jsonb,p_payment_method text,
  p_order_type text,p_discount_amount numeric
) returns integer language plpgsql security invoker set search_path=public as $$
declare
  v_order public.orders%rowtype; v_item public.items%rowtype; v_line record;
  v_old integer; v_new integer; v_total numeric(10,2):=0; v_count integer;
  v_modifiers jsonb; v_extra numeric(10,2); v_resolved jsonb:='[]'::jsonb;
  v_batch record;
begin
  if p_order_id is null then raise exception 'Order ID required'; end if;
  if p_payment_method not in ('cash','card','transfer') or p_payment_method is null then raise exception 'Invalid payment method'; end if;
  if p_order_type not in ('takeaway','dining','party') or p_order_type is null then raise exception 'Invalid order type'; end if;
  if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 then raise exception 'Corrected bill cannot be empty'; end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.status<>'completed' then raise exception 'Completed order not found'; end if;

  for v_line in select distinct item_id from(
    select item_id from public.order_items where order_id=p_order_id
    union all select item_id from jsonb_to_recordset(p_items)l(item_id uuid)
  )x order by item_id loop
    select * into v_item from public.items where id=v_line.item_id;
    if not found then raise exception 'Menu item not found'; end if;
    if v_item.stock_quantity is not null then
      select * into v_item from public.items where id=v_line.item_id for update;
    end if;
    select coalesce(sum(quantity),0)::integer into v_old from public.order_items
      where order_id=p_order_id and item_id=v_item.id;
    select coalesce(sum(quantity),0)::integer into v_new from jsonb_to_recordset(p_items)
      l(item_id uuid,quantity integer) where item_id=v_item.id;
    if v_new>0 and v_item.is_available is not true then raise exception 'Item % is unavailable',v_item.name; end if;
    if v_item.stock_quantity is not null then
      if v_item.stock_quantity+v_old<v_new then raise exception 'Insufficient stock for %',v_item.name; end if;
      update public.items set stock_quantity=stock_quantity+v_old-v_new where id=v_item.id;
      get diagnostics v_count=row_count;
      if v_count<>1 then raise exception 'Stock update denied'; end if;
    end if;
  end loop;

  for v_line in select stock_batch_id from jsonb_to_recordset(p_items)
    l(stock_batch_id uuid) where stock_batch_id is not null
    group by stock_batch_id order by stock_batch_id loop
    select * into v_batch from public.item_stock_price_batches
      where id=v_line.stock_batch_id for update;
    if not found then raise exception 'Stock price batch no longer exists'; end if;
    if v_batch.remaining_quantity+
      coalesce((select sum(quantity)::integer from public.order_items
        where order_id=p_order_id and stock_price_batch_id=v_batch.id),0) <
      (select sum(quantity)::integer from jsonb_to_recordset(p_items)
        l(stock_batch_id uuid,quantity integer) where stock_batch_id=v_batch.id)
      then raise exception 'Insufficient stock at the selected printed price'; end if;
  end loop;

  for v_line in select input.line raw_line,l.*
    from jsonb_array_elements(p_items) with ordinality input(line,position)
    cross join lateral jsonb_to_record(input.line)
      l(item_id uuid,quantity integer,unit_price numeric,party_surcharge numeric,
        modifiers jsonb,stock_batch_id uuid)
    order by input.position loop
    select * into strict v_item from public.items where id=v_line.item_id;
    if p_order_type='party' and v_line.party_surcharge is not null
       and v_line.party_surcharge<>v_item.party_surcharge then
      raise exception 'Party surcharge changed. Refresh the menu and bill';
    end if;
    if v_item.stock_quantity is not null and v_item.stock_source_item_id is null then
      select * into v_batch from public.item_stock_price_batches
        where id=v_line.stock_batch_id and item_id=v_item.id;
      if not found or v_batch.selling_price<>v_line.unit_price then
        raise exception 'Printed price batch changed for %',v_item.name;
      end if;
    elsif v_line.stock_batch_id is not null or v_line.unit_price<>v_item.price then
      raise exception 'Price changed for %',v_item.name;
    end if;
    v_modifiers:=public.resolve_corrected_item_modifiers(
      p_order_id,v_item.id,coalesce(v_line.modifiers,'[]'::jsonb));
    v_resolved:=v_resolved||jsonb_build_array(
      v_line.raw_line||jsonb_build_object('modifiers',v_modifiers));
    select coalesce(sum((x->>'unit_price')::numeric*(x->>'quantity')::integer),0)
      into v_extra from jsonb_array_elements(v_modifiers)x;
    v_total:=v_total+(v_line.unit_price+case when p_order_type='party' then v_item.party_surcharge else 0 end)*v_line.quantity+v_extra;
  end loop;
  if p_discount_amount is null or p_discount_amount<0 or p_discount_amount>v_total
     or p_discount_amount<>round(p_discount_amount,2) then raise exception 'Invalid discount'; end if;

  insert into public.order_corrections(order_id,previous_receipt)
    values(p_order_id,public.get_order_receipt(p_order_id,null));
  delete from public.order_items where order_id=p_order_id;
  for v_line in select l.*,input.position::integer line_position
    from jsonb_array_elements(v_resolved) with ordinality input(line,position)
    cross join lateral jsonb_to_record(input.line)
      l(item_id uuid,quantity integer,unit_price numeric,modifiers jsonb,stock_batch_id uuid)
    order by input.position loop
    select * into strict v_item from public.items where id=v_line.item_id;
    v_modifiers:=coalesce(v_line.modifiers,'[]'::jsonb);
    select coalesce(sum((x->>'unit_price')::numeric*(x->>'quantity')::integer),0)
      into v_extra from jsonb_array_elements(v_modifiers)x;
    insert into public.order_items(order_id,item_id,quantity,unit_price,subtotal,
      item_name,line_position,modifiers,stock_price_batch_id)
    values(p_order_id,v_item.id,v_line.quantity,
      v_line.unit_price+case when p_order_type='party' then v_item.party_surcharge else 0 end,
      v_line.quantity*(v_line.unit_price+case when p_order_type='party' then v_item.party_surcharge else 0 end)+v_extra,
      v_item.name,v_line.line_position,v_modifiers,v_line.stock_batch_id);
  end loop;
  update public.orders set total_amount=v_total-p_discount_amount,
    discount_amount=p_discount_amount,payment_method=p_payment_method,
    order_type=p_order_type where id=p_order_id;
  get diagnostics v_count=row_count;
  if v_count<>1 then raise exception 'Order update denied'; end if;
  return v_order.order_number;
end $$;
revoke all on function public.correct_issued_order(uuid,jsonb,text,text,numeric) from public,anon;
grant execute on function public.correct_issued_order(uuid,jsonb,text,text,numeric) to authenticated;

create or replace function public.restore_voided_price_batches()
returns trigger language plpgsql security invoker set search_path=public as $$
declare v_line record;
begin
  if old.status='completed' and new.status='voided' and exists(
    select 1 from public.order_voids where order_id=new.id and tracked_stock_restocked
  ) then
    for v_line in select stock_price_batch_id,item_id,sum(quantity)::integer quantity
      from public.order_items where order_id=new.id and stock_price_batch_id is not null
      group by stock_price_batch_id,item_id loop
      update public.item_stock_price_batches
        set remaining_quantity=remaining_quantity+v_line.quantity
        where id=v_line.stock_price_batch_id
          and remaining_quantity<=received_quantity-v_line.quantity;
      if not found then raise exception 'Voided price batch could not be restored'; end if;
      perform public.refresh_item_fifo_price(v_line.item_id);
    end loop;
  end if;
  return new;
end $$;
drop trigger if exists restore_voided_price_batches on public.orders;
create trigger restore_voided_price_batches after update of status on public.orders
for each row execute function public.restore_voided_price_batches();

notify pgrst,'reload schema';
commit;
