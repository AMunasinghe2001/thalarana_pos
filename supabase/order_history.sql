-- Run after the UPDATED checkout_order.sql. Read access remains subject to RLS.
begin;
alter table public.order_items add column if not exists item_name text;
alter table public.order_items add column if not exists line_position integer;
create index if not exists orders_history_idx on public.orders(created_at desc, id desc) where status = 'completed';
create index if not exists order_items_order_id_idx on public.order_items(order_id);

-- New inserts outside checkout also preserve a name when the caller can read it.
-- Do not backfill old names as though they were original sale-time snapshots.
create or replace function public.capture_receipt_item_name()
returns trigger language plpgsql security invoker set search_path = public as $$
begin
  if new.item_name is null then select name into new.item_name from public.items where id = new.item_id; end if;
  return new;
end $$;
drop trigger if exists capture_receipt_item_name on public.order_items;
create trigger capture_receipt_item_name before insert on public.order_items
for each row execute function public.capture_receipt_item_name();

create or replace function public.get_order_history(
  p_start date, p_end date, p_search text default '', p_type text default null,
  p_limit integer default 25, p_before_created_at timestamptz default null, p_before_id uuid default null
) returns jsonb language plpgsql security invoker set search_path = public as $$
declare v_result jsonb; v_search text := lower(ltrim(btrim(coalesce(p_search,'')), '#'));
begin
  if p_start is null or p_end is null or p_end < p_start or p_end - p_start > 3660 then raise exception 'Invalid history date range'; end if;
  if p_limit is null or p_limit not between 1 and 100 then raise exception 'Invalid page size'; end if;
  if p_type is not null and p_type not in ('takeaway','dining','party') then raise exception 'Invalid order type'; end if;
  if (p_before_created_at is null) <> (p_before_id is null) then raise exception 'Incomplete page cursor'; end if;
  with fetched as (
    select id, order_number, created_at, order_type, payment_method,
      round(total_amount*100)::bigint as total_cents, round(discount_amount*100)::bigint as discount_cents
    from public.orders o where status = 'completed'
      and created_at >= (p_start::timestamp at time zone 'Asia/Colombo')
      and created_at < ((p_end + 1)::timestamp at time zone 'Asia/Colombo')
      and (p_type is null or order_type = p_type)
      and (v_search = '' or case when v_search ~ '^[0-9]+$' then order_number::text = v_search
        else position(v_search in lower(id::text)) > 0 or position(v_search in lower(order_type)) > 0 end)
      and (p_before_created_at is null or (created_at,id) < (p_before_created_at,p_before_id))
    order by created_at desc, id desc limit p_limit + 1
  ), page as (select * from fetched order by created_at desc,id desc limit p_limit)
  select jsonb_build_object('orders', (select coalesce(jsonb_agg(to_jsonb(p) order by created_at desc,id desc),'[]'::jsonb) from page p),
    'has_more', (select count(*) > p_limit from fetched)) into v_result;
  return v_result;
end $$;

create or replace function public.get_order_receipt(p_order_id uuid default null, p_order_number integer default null)
returns jsonb language plpgsql security invoker set search_path = public as $$
declare v_order public.orders%rowtype; v_lines jsonb;
begin
  if (p_order_id is null) = (p_order_number is null) then raise exception 'Supply either order ID or order number'; end if;
  begin
    select * into strict v_order from public.orders where status = 'completed'
      and ((p_order_id is not null and id = p_order_id) or (p_order_number is not null and order_number = p_order_number));
  exception when no_data_found then raise exception 'Order not found or access denied';
    when too_many_rows then raise exception 'Ambiguous order number; open the receipt using its order ID';
  end;
  select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'item_id', l.item_id,
    'name', coalesce(l.item_name, i.name, '[Item unavailable]'),
    'name_is_snapshot', l.item_name is not null, 'quantity', l.quantity,
    'unit_price_cents', round(l.unit_price*100)::bigint, 'subtotal_cents', round(l.subtotal*100)::bigint,
    'modifiers', coalesce(l.modifiers, '[]'::jsonb))
    order by l.line_position nulls last,l.id),'[]'::jsonb) into v_lines
  from public.order_items l left join public.items i on i.id = l.item_id where l.order_id = v_order.id;
  return jsonb_build_object('id', v_order.id, 'order_number', v_order.order_number,
    'created_at', v_order.created_at, 'order_type', v_order.order_type,
    'payment_method', v_order.payment_method, 'total_cents', round(v_order.total_amount*100)::bigint,
    'discount_cents', round(v_order.discount_amount*100)::bigint, 'lines', v_lines);
end $$;
grant execute on function public.get_order_history(date,date,text,text,integer,timestamptz,uuid) to anon, authenticated;
grant execute on function public.get_order_receipt(uuid,integer) to anon, authenticated;
notify pgrst, 'reload schema';
commit;
-- Existing orders/order_items/items SELECT policies are required. This script
-- grants no new table access and never changes order totals or stock quantities.
