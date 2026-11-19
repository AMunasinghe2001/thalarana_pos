-- Top selling menu items for an inclusive Sri Lanka business-date range.
-- Apply after checkout_order.sql and order_history.sql.
create or replace function public.get_top_selling_products(
  p_start date,
  p_end date,
  p_limit integer default 8
)
returns table(item_name text, quantity_sold bigint, amount_cents bigint)
language sql stable security invoker set search_path = public as $$
  select coalesce(line.item_name, item.name, '[Deleted item]') as item_name,
    sum(line.quantity)::bigint as quantity_sold,
    round(sum(line.subtotal) * 100)::bigint as amount_cents
  from public.orders as orders
  join public.order_items as line on line.order_id = orders.id
  left join public.items as item on item.id = line.item_id
  where orders.status = 'completed'
    and orders.created_at >= (p_start::timestamp at time zone 'Asia/Colombo')
    and orders.created_at < ((p_end + 1)::timestamp at time zone 'Asia/Colombo')
  group by line.item_id, coalesce(line.item_name, item.name, '[Deleted item]')
  order by sum(line.quantity) desc, sum(line.subtotal) desc, item_name
  limit greatest(1, least(coalesce(p_limit, 8), 12));
$$;

grant execute on function public.get_top_selling_products(date,date,integer)
  to anon, authenticated;
notify pgrst, 'reload schema';
