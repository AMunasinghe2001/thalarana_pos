-- Item-wise and category-wise sales movement, including menu entries with no
-- completed sales in the selected business-date range.
create or replace function public.get_sales_movement(
  p_start date,
  p_end date,
  p_group text default 'item'
)
returns table(item_name text, quantity_sold bigint, amount_cents bigint)
language sql stable security invoker set search_path = public as $$
  with sold as (
    select line.item_id,
      sum(line.quantity)::bigint as quantity_sold,
      round(sum(line.subtotal) * 100)::bigint as amount_cents
    from public.orders o
    join public.order_items line on line.order_id = o.id
    where o.status = 'completed'
      and o.created_at >= (p_start::timestamp at time zone 'Asia/Colombo')
      and o.created_at < ((p_end + 1)::timestamp at time zone 'Asia/Colombo')
    group by line.item_id
  )
  select case when p_group = 'category' then c.name else i.name end as item_name,
    coalesce(sum(s.quantity_sold), 0)::bigint as quantity_sold,
    coalesce(sum(s.amount_cents), 0)::bigint as amount_cents
  from public.items i
  join public.categories c on c.id = i.category_id
  left join sold s on s.item_id = i.id
  where p_group in ('item', 'category')
  group by case when p_group = 'category' then c.name else i.name end
  order by quantity_sold desc, amount_cents desc, item_name
  limit 200;
$$;

grant execute on function public.get_sales_movement(date,date,text)
  to anon, authenticated;
notify pgrst, 'reload schema';
