-- Apply after stock_valuation_report.sql, supplier_purchase_stock_conversion.sql,
-- grn_stock_in.sql and stock_price_batches.sql. Rerunnable; historical order
-- costs are deliberately not guessed from today's purchase prices.
begin;

alter table public.items add column if not exists default_cost numeric(12,4);
alter table public.items drop constraint if exists items_default_cost_check;
alter table public.items add constraint items_default_cost_check
  check (default_cost is null or default_cost between 0 and 99999999.9999);

-- Purchase quantity is in packs/cases/singles, stock_units includes free units.
-- A zero-cost FOC-only receipt is a known zero cost; missing receipt data is NULL.
create or replace function public.get_grn_effective_unit_cost(
  p_qty_bought numeric, p_items_inside_pack integer,
  p_cost_per_purchase_unit numeric, p_free_individual_items integer default 0
) returns numeric language sql immutable set search_path=public as $$
  select case
    when p_qty_bought is null or p_items_inside_pack is null
      or p_cost_per_purchase_unit is null or p_free_individual_items is null
      or p_qty_bought < 0 or p_items_inside_pack <= 0
      or p_cost_per_purchase_unit < 0 or p_free_individual_items < 0
      or p_qty_bought * p_items_inside_pack + p_free_individual_items <= 0
    then null
    else p_qty_bought * p_cost_per_purchase_unit /
      (p_qty_bought * p_items_inside_pack + p_free_individual_items)
  end;
$$;

-- For a selected FIFO batch use its exact GRN line first. Legacy/manual stock
-- uses the latest recorded receipt, then an explicit item default cost.
create or replace function public.get_effective_unit_cost(
  p_item_id uuid, p_stock_batch_id uuid default null
) returns numeric language plpgsql stable security invoker
set search_path=public as $$
declare v_cost numeric; v_default numeric; v_tracked boolean;
begin
  select i.default_cost, i.stock_quantity is not null
    into v_default, v_tracked from public.items i where i.id=p_item_id;
  if not found then return null; end if;
  if v_tracked and p_stock_batch_id is not null then
    select public.get_grn_effective_unit_cost(
      l.quantity, coalesce(l.units_per_purchase_unit,1), l.unit_cost,
      coalesce(l.free_stock_units,0)) into v_cost
    from public.item_stock_price_batches b
    join public.supplier_purchase_items l on l.id=b.supplier_purchase_item_id
    where b.id=p_stock_batch_id and b.item_id=p_item_id
      and l.item_id=p_item_id and coalesce(b.supplier_source_inferred,false)=false;
    if v_cost is not null then return v_cost; end if;
  end if;
  if v_tracked then
    select public.get_grn_effective_unit_cost(
      l.quantity, coalesce(l.units_per_purchase_unit,1), l.unit_cost,
      coalesce(l.free_stock_units,0)) into v_cost
    from public.supplier_purchase_items l
    join public.supplier_purchases p on p.id=l.purchase_id
    where l.item_id=p_item_id
      and public.get_grn_effective_unit_cost(
        l.quantity,coalesce(l.units_per_purchase_unit,1),l.unit_cost,
        coalesce(l.free_stock_units,0)) is not null
    order by p.purchase_date desc,p.created_at desc,l.id desc limit 1;
    if v_cost is not null then return v_cost; end if;
  end if;
  return v_default;
end $$;

alter table public.order_items
  add column if not exists unit_cost_at_sale numeric(12,4);
alter table public.order_items
  add column if not exists unit_price_at_sale numeric(12,2);
alter table public.order_items drop constraint if exists order_items_sale_cost_check;
alter table public.order_items add constraint order_items_sale_cost_check check (
  (unit_cost_at_sale is null or unit_cost_at_sale>=0)
  and (unit_price_at_sale is null or unit_price_at_sale>=0)
);

create or replace function public.snapshot_order_item_cost()
returns trigger language plpgsql security invoker set search_path=public as $$
declare v_item public.items%rowtype; v_source_cost numeric;
begin
  select * into v_item from public.items where id=new.item_id;
  if not found then raise exception 'Sale item not found'; end if;
  new.unit_price_at_sale:=new.unit_price;
  if v_item.stock_quantity is not null then
    new.unit_cost_at_sale:=public.get_effective_unit_cost(
      new.item_id,new.stock_price_batch_id);
  elsif v_item.default_cost is not null then
    new.unit_cost_at_sale:=v_item.default_cost;
  elsif v_item.stock_source_item_id is not null then
    v_source_cost:=public.get_effective_unit_cost(v_item.stock_source_item_id);
    new.unit_cost_at_sale:=case when v_source_cost is null then null
      else v_source_cost*v_item.stock_units_per_sale end;
  else
    new.unit_cost_at_sale:=null;
  end if;
  return new;
end $$;
-- BEFORE triggers execute by name: this runs after the existing batch/source
-- selection triggers, and covers paid, split, offline and corrected orders.
drop trigger if exists zzz_snapshot_order_item_cost on public.order_items;
create trigger zzz_snapshot_order_item_cost before insert on public.order_items
for each row execute function public.snapshot_order_item_cost();

drop function if exists public.get_stock_valuation_report();
create function public.get_stock_valuation_report()
returns table(
  item_id uuid,item_name text,category_name text,stock_quantity integer,
  cost_known_quantity integer,cost_unknown_quantity integer,
  cost_value numeric(12,2),retail_value numeric(12,2),
  effective_unit_cost numeric(12,4),unit_profit numeric(12,4),
  expected_profit_on_stock numeric(12,2)
) language sql stable security invoker set search_path=public as $$
  with tracked as (
    select i.id,i.name,i.stock_quantity,i.price,c.name as category_name,
      public.get_effective_unit_cost(i.id) as fallback_cost
    from public.items i left join public.categories c on c.id=i.category_id
    where i.stock_quantity is not null and i.stock_source_item_id is null
  ), batches as (
    select t.id as item_id,b.remaining_quantity,b.selling_price,
      public.get_effective_unit_cost(t.id,b.id) as unit_cost,
      coalesce(sum(b.remaining_quantity) over (
        partition by t.id order by b.received_at,b.id
        rows between unbounded preceding and 1 preceding),0) as prior_units,
      t.stock_quantity
    from tracked t join public.item_stock_price_batches b
      on b.item_id=t.id and b.remaining_quantity>0
  ), allocated as (
    select item_id,selling_price,unit_cost,
      least(remaining_quantity,greatest(stock_quantity-prior_units,0))::integer as qty
    from batches
  ), sums as (
    select item_id,coalesce(sum(qty),0)::integer as covered_qty,
      coalesce(sum(qty) filter(where unit_cost is not null),0)::integer as known_qty,
      coalesce(sum(qty*unit_cost) filter(where unit_cost is not null),0) as known_cost,
      coalesce(sum(qty*selling_price),0) as covered_retail
    from allocated where qty>0 group by item_id
  ), valuation_rows as (
    select t.*,
      least(t.stock_quantity,coalesce(s.covered_qty,0)) as covered_qty,
      coalesce(s.known_qty,0)+case when t.fallback_cost is null then 0
        else greatest(t.stock_quantity-coalesce(s.covered_qty,0),0) end as known_qty,
      coalesce(s.known_cost,0)+case when t.fallback_cost is null then 0
        else greatest(t.stock_quantity-coalesce(s.covered_qty,0),0)*t.fallback_cost end as known_cost,
      coalesce(s.covered_retail,0)+
        greatest(t.stock_quantity-coalesce(s.covered_qty,0),0)*t.price as retail
    from tracked t left join sums s on s.item_id=t.id
  )
  select v.id,v.name,v.category_name,v.stock_quantity,
    v.known_qty::integer,(v.stock_quantity-v.known_qty)::integer,
    round(v.known_cost,2)::numeric(12,2),round(v.retail,2)::numeric(12,2),
    case when v.stock_quantity>0 and v.known_qty=v.stock_quantity
      then round(v.known_cost/v.stock_quantity,4)::numeric(12,4) else null end,
    case when v.stock_quantity>0 and v.known_qty=v.stock_quantity
      then round((v.retail-v.known_cost)/v.stock_quantity,4)::numeric(12,4) else null end,
    case when v.known_qty=v.stock_quantity
      then round(v.retail-v.known_cost,2)::numeric(12,2) else null end
  from valuation_rows v order by v.name;
$$;

create or replace function public.get_non_tracked_margin_report()
returns table(item_id uuid,item_name text,selling_price numeric(10,2),
  estimated_unit_cost numeric(12,4),unit_margin numeric(12,4),cost_state text)
language sql stable security invoker set search_path=public as $$
  select i.id,i.name,i.price,c.cost,
    case when c.cost is null then null else i.price-c.cost end,
    case when c.cost is null then 'Not tracked' else 'Estimated' end
  from public.items i
  cross join lateral (select coalesce(i.default_cost,
    case when i.stock_source_item_id is null then null
      else public.get_effective_unit_cost(i.stock_source_item_id)*i.stock_units_per_sale end
  ) as cost) c
  where i.stock_quantity is null order by i.name;
$$;

-- Gross margin is unavailable when a completed line lacks cost or has menu
-- modifiers without separately captured ingredient costs. Discounts are
-- already deducted from orders.total_amount.
create or replace function public.get_realized_profit_report(p_start date,p_end date)
returns table(net_sales numeric(14,2),known_cost numeric(14,2),
  unknown_lines bigint,realized_profit numeric(14,2))
language sql stable security invoker set search_path=public as $$
  with selected as (
    select o.id,o.total_amount from public.orders o
    where o.status='completed' and
      (o.created_at at time zone 'Asia/Colombo')::date between p_start and p_end
  ), sales as (
    select coalesce(sum(total_amount),0) as net_sales from selected
  ), costs as (
    select coalesce(sum(l.quantity*l.unit_cost_at_sale)
      filter(where l.unit_cost_at_sale is not null
        and coalesce(l.modifiers,'[]'::jsonb)='[]'::jsonb),0) as known_cost,
      count(*) filter(where l.unit_cost_at_sale is null
        or coalesce(l.modifiers,'[]'::jsonb)<>'[]'::jsonb) as unknown_lines
    from selected s join public.order_items l on l.order_id=s.id
  )
  select round(s.net_sales,2)::numeric(14,2),
    round(c.known_cost,2)::numeric(14,2),c.unknown_lines,
    case when c.unknown_lines=0 then
      round(s.net_sales-c.known_cost,2)::numeric(14,2) else null end
  from sales s cross join costs c;
$$;

grant execute on function public.get_grn_effective_unit_cost(numeric,integer,numeric,integer)
  to anon,authenticated;
grant execute on function public.get_effective_unit_cost(uuid,uuid)
  to anon,authenticated;
grant execute on function public.get_stock_valuation_report()
  to anon,authenticated;
grant execute on function public.get_non_tracked_margin_report()
  to anon,authenticated;
grant execute on function public.get_realized_profit_report(date,date)
  to anon,authenticated;
notify pgrst,'reload schema';
commit;
