-- Apply after costing_profit_architecture.sql. Replaces the valuation RPC
-- without changing the sale-time snapshot policy. No historical backfill.
-- Known = remaining FIFO units linked to their exact GRN purchase line.
-- Estimated = unlinked/legacy units valued with latest valid purchase cost,
-- then explicit items.default_cost. Unknown never becomes a zero cost.
begin;

drop function if exists public.get_stock_valuation_report();
create function public.get_stock_valuation_report()
returns table(
  item_id uuid, item_name text, category_name text, stock_quantity integer,
  cost_known_quantity integer, cost_unknown_quantity integer,
  cost_value numeric(12,2), retail_value numeric(12,2),
  effective_unit_cost numeric(12,4), unit_profit numeric(12,4),
  expected_profit_on_stock numeric(12,2),
  cost_estimated_quantity integer, cost_history_quantity integer,
  cost_default_quantity integer, known_cost_value numeric(12,2),
  estimated_cost_value numeric(12,2)
) language sql stable security invoker set search_path = public as $$
  with tracked as (
    select i.id, i.name, i.stock_quantity, i.price, i.default_cost,
      c.name as category_name,
      (
        select public.get_grn_effective_unit_cost(
          l.quantity, coalesce(l.units_per_purchase_unit, 1),
          l.unit_cost, coalesce(l.free_stock_units, 0))
        from public.supplier_purchase_items l
        join public.supplier_purchases p on p.id = l.purchase_id
        where l.item_id = i.id
          and public.get_grn_effective_unit_cost(
            l.quantity, coalesce(l.units_per_purchase_unit, 1),
            l.unit_cost, coalesce(l.free_stock_units, 0)) is not null
        order by p.purchase_date desc, p.created_at desc, l.id desc
        limit 1
      ) as history_cost
    from public.items i
    left join public.categories c on c.id = i.category_id
    where i.stock_quantity is not null and i.stock_source_item_id is null
  ), batches as (
    select t.id as item_id, t.stock_quantity, b.remaining_quantity,
      b.selling_price, t.history_cost, t.default_cost,
      case when l.id is not null then public.get_grn_effective_unit_cost(
        l.quantity, coalesce(l.units_per_purchase_unit, 1),
        l.unit_cost, coalesce(l.free_stock_units, 0)) end as grn_cost,
      coalesce(sum(b.remaining_quantity) over (
        partition by t.id order by b.received_at, b.id
        rows between unbounded preceding and 1 preceding
      ), 0) as prior_units
    from tracked t
    join public.item_stock_price_batches b
      on b.item_id = t.id and b.remaining_quantity > 0
    left join public.supplier_purchase_items l
      on l.id = b.supplier_purchase_item_id and l.item_id = t.id
      and coalesce(b.supplier_source_inferred, false) = false
  ), costed as (
    select item_id, selling_price,
      least(remaining_quantity,
        greatest(stock_quantity - prior_units, 0))::integer as qty,
      case when grn_cost is not null then 'known'
        when history_cost is not null then 'history'
        when default_cost is not null then 'default'
        else 'unknown' end as cost_source,
      coalesce(grn_cost, history_cost, default_cost) as unit_cost
    from batches
  ), sums as (
    select item_id,
      coalesce(sum(qty), 0)::integer as covered_qty,
      coalesce(sum(qty) filter (where cost_source = 'known'), 0)::integer as known_qty,
      coalesce(sum(qty) filter (where cost_source = 'history'), 0)::integer as history_qty,
      coalesce(sum(qty) filter (where cost_source = 'default'), 0)::integer as default_qty,
      coalesce(sum(qty * unit_cost) filter (where cost_source = 'known'), 0) as known_value,
      coalesce(sum(qty * unit_cost) filter (where cost_source in ('history','default')), 0) as estimated_value,
      coalesce(sum(qty * selling_price), 0) as covered_retail
    from costed where qty > 0 group by item_id
  ), calculated as (
    select t.*,
      greatest(t.stock_quantity - coalesce(s.covered_qty, 0), 0)::integer as orphan_qty,
      coalesce(s.known_qty, 0)::integer as known_qty,
      (coalesce(s.history_qty, 0) + case
        when t.history_cost is null then 0
        else greatest(t.stock_quantity - coalesce(s.covered_qty, 0), 0)
      end)::integer as history_qty,
      (coalesce(s.default_qty, 0) + case
        when t.history_cost is not null or t.default_cost is null then 0
        else greatest(t.stock_quantity - coalesce(s.covered_qty, 0), 0)
      end)::integer as default_qty,
      coalesce(s.known_value, 0) as known_value,
      (coalesce(s.estimated_value, 0) +
        greatest(t.stock_quantity - coalesce(s.covered_qty, 0), 0) *
        coalesce(t.history_cost, t.default_cost, 0)) as estimated_value,
      (coalesce(s.covered_retail, 0) +
        greatest(t.stock_quantity - coalesce(s.covered_qty, 0), 0) * t.price) as retail
    from tracked t left join sums s on s.item_id = t.id
  ), totals as (
    select *, (history_qty + default_qty)::integer as estimated_qty,
      (stock_quantity - known_qty - history_qty - default_qty)::integer as unknown_qty,
      (round(known_value, 2) + round(estimated_value, 2)) as total_cost
    from calculated
  )
  select v.id, v.name, v.category_name, v.stock_quantity,
    v.known_qty, v.unknown_qty,
    v.total_cost::numeric(12,2), round(v.retail, 2)::numeric(12,2),
    case when v.stock_quantity > 0 and v.unknown_qty = 0 then
      round(v.total_cost / v.stock_quantity, 4)::numeric(12,4) end,
    case when v.stock_quantity > 0 and v.unknown_qty = 0 then
      round((v.retail - v.total_cost) / v.stock_quantity, 4)::numeric(12,4) end,
    case when v.unknown_qty = 0 then
      round(v.retail - v.total_cost, 2)::numeric(12,2) end,
    v.estimated_qty, v.history_qty, v.default_qty,
    round(v.known_value, 2)::numeric(12,2),
    round(v.estimated_value, 2)::numeric(12,2)
  from totals v order by v.name;
$$;

grant execute on function public.get_stock_valuation_report() to anon, authenticated;
notify pgrst, 'reload schema';
commit;
