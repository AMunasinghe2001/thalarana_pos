-- Product/category sales and gross profit using sale-time cost snapshots.
-- Apply after costing_profit_architecture.sql and backend_role_security.sql.
begin;

drop function if exists public.get_product_profitability_report(date,date,text);
create function public.get_product_profitability_report(
  p_start date,
  p_end date,
  p_group text default 'item'
) returns table(
  label text,
  quantity_sold bigint,
  gross_sales_cents bigint,
  discount_cents bigint,
  net_sales_cents bigint,
  known_cost_cents bigint,
  unknown_lines bigint,
  gross_profit_cents bigint
) language plpgsql stable security invoker set search_path = public as $$
begin
  if p_start is null or p_end is null or p_end < p_start
    or p_end - p_start > 3660 or p_group is null
    or p_group not in ('item','category') then
    raise exception 'Choose a valid product profitability report range';
  end if;

  return query
  with selected_orders as (
    select o.id, coalesce(o.discount_amount, 0) as discount_amount
    from public.orders o
    where o.status = 'completed'
      and (o.created_at at time zone 'Asia/Colombo')::date between p_start and p_end
  ), raw_lines as (
    select o.id as order_id,
      line.item_name,
      coalesce(category.name, 'Uncategorized') as category_name,
      line.quantity::bigint as quantity,
      line.subtotal::numeric as subtotal,
      o.discount_amount::numeric as bill_discount,
      sum(line.subtotal::numeric) over (partition by o.id) as order_subtotal,
      case
        when line.unit_cost_at_sale is not null
          and coalesce(line.modifiers, '[]'::jsonb) = '[]'::jsonb
        then line.quantity * line.unit_cost_at_sale
        else null
      end as line_cost
    from selected_orders o
    join public.order_items line on line.order_id = o.id
    left join public.items item on item.id = line.item_id
    left join public.categories category on category.id = item.category_id
  ), allocated as (
    select *, case when order_subtotal > 0 then
      least(subtotal, bill_discount * subtotal / order_subtotal)
      else 0::numeric end as allocated_discount
    from raw_lines
  ), grouped as (
    select
      case when p_group = 'category' then category_name else item_name end as label,
      sum(quantity)::bigint as quantity_sold,
      round(sum(subtotal) * 100)::bigint as gross_sales_cents,
      round(sum(allocated_discount) * 100)::bigint as discount_cents,
      round(sum(subtotal - allocated_discount) * 100)::bigint as net_sales_cents,
      round(coalesce(sum(line_cost),0) * 100)::bigint as known_cost_cents,
      count(*) filter (where line_cost is null)::bigint as unknown_lines
    from allocated
    group by case when p_group = 'category' then category_name else item_name end
  )
  select g.label, g.quantity_sold, g.gross_sales_cents, g.discount_cents,
    g.net_sales_cents, g.known_cost_cents, g.unknown_lines,
    case when g.unknown_lines = 0
      then g.net_sales_cents - g.known_cost_cents else null end
  from grouped g
  order by g.net_sales_cents desc, g.quantity_sold desc, g.label;
end;
$$;

revoke all on function public.get_product_profitability_report(date,date,text)
  from public, anon;
grant execute on function public.get_product_profitability_report(date,date,text)
  to authenticated;
notify pgrst, 'reload schema';
commit;
