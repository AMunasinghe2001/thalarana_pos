-- Apply after inventory.sql, stock_price_batches.sql and
-- supplier_purchase_stock_conversion.sql.
--
-- Current stock is valued from the remaining FIFO batches. Supplier-receipt
-- costs are allocated across all stock units received (including free units),
-- giving the effective cost per unit currently on hand. Stock without a
-- linked supplier receipt is intentionally returned as cost_unknown_quantity;
-- it is never silently included at a guessed cost.
begin;

drop function if exists public.get_stock_valuation_report();

create function public.get_stock_valuation_report()
returns table(
  item_id uuid,
  item_name text,
  category_name text,
  stock_quantity integer,
  cost_known_quantity integer,
  cost_unknown_quantity integer,
  cost_value numeric(12,2),
  retail_value numeric(12,2)
)
language sql stable security invoker set search_path = public as $$
  with tracked_items as (
    select i.id, i.name, i.stock_quantity, i.price, c.name as category_name
    from public.items i
    left join public.categories c on c.id = i.category_id
    where i.stock_quantity is not null
      and i.stock_quantity > 0
      and i.stock_source_item_id is null
  ), ordered_batches as (
    select i.id as item_id, i.name as item_name, i.category_name,
      i.stock_quantity, i.price as fallback_price,
      b.remaining_quantity, b.selling_price,
      line.stock_units, line.subtotal,
      coalesce(sum(b.remaining_quantity) over (
        partition by i.id order by b.received_at, b.id
        rows between unbounded preceding and 1 preceding
      ), 0) as earlier_quantity
    from tracked_items i
    join public.item_stock_price_batches b
      on b.item_id = i.id and b.remaining_quantity > 0
    left join public.supplier_purchase_items line
      on line.id = b.supplier_purchase_item_id
  ), allocated_batches as (
    select *, least(
      remaining_quantity,
      greatest(stock_quantity - earlier_quantity, 0)
    )::integer as valued_quantity
    from ordered_batches
  ), item_totals as (
    select item_id, max(item_name) as item_name,
      max(category_name) as category_name, max(stock_quantity) as stock_quantity,
      coalesce(sum(valued_quantity), 0)::integer as covered_quantity,
      coalesce(sum(valued_quantity) filter (
        where stock_units is not null and stock_units > 0
      ), 0)::integer as cost_known_quantity,
      coalesce(sum(valued_quantity * subtotal / stock_units) filter (
        where stock_units is not null and stock_units > 0
      ), 0)::numeric(12,2) as cost_value,
      coalesce(sum(valued_quantity * selling_price), 0)::numeric(12,2) as batch_retail_value
    from allocated_batches
    where valued_quantity > 0
    group by item_id
  )
  select i.id, i.name, i.category_name, i.stock_quantity,
    coalesce(t.cost_known_quantity, 0),
    greatest(i.stock_quantity - coalesce(t.cost_known_quantity, 0), 0),
    coalesce(t.cost_value, 0)::numeric(12,2),
    (
      coalesce(t.batch_retail_value, 0) +
      greatest(i.stock_quantity - coalesce(t.covered_quantity, 0), 0) * i.price
    )::numeric(12,2)
  from tracked_items i
  left join item_totals t on t.item_id = i.id
  order by i.name;
$$;

grant execute on function public.get_stock_valuation_report() to anon, authenticated;
notify pgrst, 'reload schema';
commit;
