-- DEMO ONLY: prepare tracked menu items and receive sample stock through the
-- same supplier-purchase and GRN RPCs used by the app.
-- Run in Supabase SQL Editor after suppliers.sql,
-- supplier_purchase_stock_conversion.sql, and grn_stock_in.sql.
-- Safe to rerun: fixed client purchase IDs prevent duplicate receipts.
-- This creates unpaid DEMO supplier invoices and therefore demo payables.
begin;

create temporary table thalarana_demo_stock (
  category text not null,
  item_name text not null,
  selling_price numeric(10,2) not null,
  supplier_name text not null,
  purchase_qty integer not null,
  purchase_unit text not null,
  units_per_purchase integer not null,
  free_units integer not null default 0,
  unit_cost_cents bigint not null,
  purchase_offset_days integer not null,
  invoice_ref text not null,
  client_purchase_id uuid not null
) on commit drop;

insert into thalarana_demo_stock values
  ('Beverages', 'Bottled Water 1L', 160, 'Ceylon Beverages (Pvt) Ltd',
   5, 'case', 12, 0, 100000, 7, 'DEMO-CB-2026-01',
   '90000000-0000-4000-8000-000000000001'),
  ('Beverages', 'Cola 400ml', 200, 'Ceylon Beverages (Pvt) Ltd',
   4, 'case', 24, 0, 340000, 7, 'DEMO-CB-2026-01',
   '90000000-0000-4000-8000-000000000001'),
  ('Beverages', 'Orange Soda 400ml', 200, 'Ceylon Beverages (Pvt) Ltd',
   3, 'case', 24, 0, 330000, 7, 'DEMO-CB-2026-01',
   '90000000-0000-4000-8000-000000000001'),
  ('Short Eats', 'Chicken Patty', 150, 'Lakmal Food & Grocery Wholesale',
   20, 'unit', 1, 0, 10000, 6, 'DEMO-LAKMAL-2026-01',
   '90000000-0000-4000-8000-000000000002'),
  ('Cigarettes', 'Cigarette - Single', 160, 'Lakmal Food & Grocery Wholesale',
   20, 'unit', 1, 0, 12000, 6, 'DEMO-LAKMAL-2026-01',
   '90000000-0000-4000-8000-000000000002'),
  ('Short Eats', 'Fish Roll', 120, 'Sampath Meat & Seafood',
   20, 'unit', 1, 0, 8000, 5, 'DEMO-SAMPATH-2026-01',
   '90000000-0000-4000-8000-000000000003');

-- Add a category/supplier only when it is not already present.
insert into public.categories(name)
select distinct seed.category
from thalarana_demo_stock seed
where not exists (
  select 1 from public.categories category
  where lower(trim(category.name)) = lower(trim(seed.category))
);

insert into public.suppliers(name, note)
select distinct seed.supplier_name, 'Supplier for demo stock-in data.'
from thalarana_demo_stock seed
where not exists (
  select 1 from public.suppliers supplier
  where lower(trim(supplier.name)) = lower(trim(seed.supplier_name))
);

-- Reuse the existing menu entries. Create only missing stockable entries.
insert into public.items(category_id, name, price, stock_quantity, is_available)
select category.id, seed.item_name, seed.selling_price, 0, true
from thalarana_demo_stock seed
join lateral (
  select id from public.categories
  where lower(trim(name)) = lower(trim(seed.category))
  order by id limit 1
) category on true
where not exists (
  select 1 from public.items item
  where item.category_id = category.id
    and lower(trim(item.name)) = lower(trim(seed.item_name))
);

-- Preserve current stock; make previously untracked selected items available
-- to the supplier stock-in form with a zero opening balance.
update public.items item
set stock_quantity = coalesce(item.stock_quantity, 0)
from thalarana_demo_stock seed
join lateral (
  select id from public.categories
  where lower(trim(name)) = lower(trim(seed.category))
  order by id limit 1
) category on true
where item.id = (
  select candidate.id from public.items candidate
  where candidate.category_id = category.id
    and lower(trim(candidate.name)) = lower(trim(seed.item_name))
  order by candidate.id limit 1
);

do $$
declare
  vendor record;
  supplier_id uuid;
  purchase_id uuid;
  purchase_lines jsonb;
  grn_lines jsonb;
begin
  for vendor in
    select supplier_name, min(purchase_offset_days) as purchase_offset_days,
           min(invoice_ref) as invoice_ref,
           min(client_purchase_id::text)::uuid as client_purchase_id
    from thalarana_demo_stock
    group by supplier_name
    order by supplier_name
  loop
    select id into supplier_id
    from public.suppliers
    where lower(trim(name)) = lower(trim(vendor.supplier_name))
      and is_active
    order by id
    limit 1;
    if supplier_id is null then
      raise exception 'Demo supplier is missing or inactive: %', vendor.supplier_name;
    end if;

    select jsonb_agg(jsonb_build_object(
      'description', item.name,
      'item_id', item.id,
      'quantity', seed.purchase_qty,
      'purchase_unit', seed.purchase_unit,
      'units_per_purchase_unit', seed.units_per_purchase,
      'inner_unit', null,
      'inner_units_per_purchase_unit', null,
      'base_units_per_inner_unit', null,
      'stock_units', seed.purchase_qty * seed.units_per_purchase + seed.free_units,
      'free_stock_units', seed.free_units,
      'unit_cost_cents', seed.unit_cost_cents,
      'selling_price_cents', round(item.price * 100)::bigint,
      'batch_number', 'DEMO-' || upper(left(regexp_replace(seed.item_name, '[^A-Za-z0-9]+', '-', 'g'), 24)),
      'expiry_date', null
    ) order by item.name)
    into purchase_lines
    from thalarana_demo_stock seed
    join public.categories category
      on lower(trim(category.name)) = lower(trim(seed.category))
    join lateral (
      select candidate.id, candidate.name, candidate.price
      from public.items candidate
      where candidate.category_id = category.id
        and lower(trim(candidate.name)) = lower(trim(seed.item_name))
      order by candidate.id limit 1
    ) item on true
    where seed.supplier_name = vendor.supplier_name;

    purchase_id := public.record_supplier_purchase(
      vendor.client_purchase_id,
      supplier_id,
      timezone('Asia/Colombo', now())::date - vendor.purchase_offset_days,
      vendor.invoice_ref,
      'DEMO DATA: illustrative stock receipt for testing the GRN form.',
      purchase_lines
    );

    select jsonb_agg(jsonb_build_object(
      'item_id', item.id,
      'batch_number', 'DEMO-' || upper(left(regexp_replace(seed.item_name, '[^A-Za-z0-9]+', '-', 'g'), 24)),
      'expiry_date', null
    ) order by item.name)
    into grn_lines
    from thalarana_demo_stock seed
    join public.categories category
      on lower(trim(category.name)) = lower(trim(seed.category))
    join lateral (
      select candidate.id, candidate.name
      from public.items candidate
      where candidate.category_id = category.id
        and lower(trim(candidate.name)) = lower(trim(seed.item_name))
      order by candidate.id limit 1
    ) item on true
    where seed.supplier_name = vendor.supplier_name;

    perform public.complete_supplier_grn(
      purchase_id,
      'DEMO-' || upper(left(regexp_replace(vendor.supplier_name, '[^A-Za-z0-9]+', '-', 'g'), 16)),
      'DEMO / test data',
      'Illustrative sample stock receipt.',
      grn_lines
    );
    supplier_id := null;
  end loop;
end $$;

-- Keep the original demo receipts visible under the Suppliers page's Today
-- filter, then add one separate, idempotent receipt for each Ceylon item type.
-- The first Ceylon receipt already contains all three item types together.
update public.supplier_purchases
set purchase_date = timezone('Asia/Colombo', now())::date
where client_purchase_id in (
  '90000000-0000-4000-8000-000000000001',
  '90000000-0000-4000-8000-000000000002',
  '90000000-0000-4000-8000-000000000003'
);

do $$
declare
  supplier_id uuid;
  purchase_id uuid;
  item record;
  seed record;
  client_id uuid;
  invoice_ref text;
  batch_ref text;
  purchase_lines jsonb;
  grn_lines jsonb;
begin
  select id into supplier_id
  from public.suppliers
  where lower(trim(name)) = lower('Ceylon Beverages (Pvt) Ltd')
    and is_active
  order by id
  limit 1;
  if supplier_id is null then
    raise exception 'Ceylon Beverages supplier is missing or inactive';
  end if;

  for seed in
    select * from thalarana_demo_stock
    where supplier_name = 'Ceylon Beverages (Pvt) Ltd'
    order by item_name
  loop
    select candidate.id, candidate.name, candidate.price
    into item
    from public.items candidate
    join public.categories category on category.id = candidate.category_id
    where lower(trim(category.name)) = lower(trim(seed.category))
      and lower(trim(candidate.name)) = lower(trim(seed.item_name))
    order by candidate.id
    limit 1;

    client_id := case seed.item_name
      when 'Bottled Water 1L' then '90000000-0000-4000-8000-000000000101'::uuid
      when 'Cola 400ml' then '90000000-0000-4000-8000-000000000102'::uuid
      else '90000000-0000-4000-8000-000000000103'::uuid
    end;
    invoice_ref := case seed.item_name
      when 'Bottled Water 1L' then 'DEMO-CB-TODAY-01'
      when 'Cola 400ml' then 'DEMO-CB-TODAY-02'
      else 'DEMO-CB-TODAY-03'
    end;
    batch_ref := 'DEMO-' || upper(left(regexp_replace(seed.item_name, '[^A-Za-z0-9]+', '-', 'g'), 24));

    purchase_lines := jsonb_build_array(jsonb_build_object(
      'description', item.name,
      'item_id', item.id,
      'quantity', 1,
      'purchase_unit', seed.purchase_unit,
      'units_per_purchase_unit', seed.units_per_purchase,
      'inner_unit', null,
      'inner_units_per_purchase_unit', null,
      'base_units_per_inner_unit', null,
      'stock_units', seed.units_per_purchase,
      'free_stock_units', 0,
      'unit_cost_cents', seed.unit_cost_cents,
      'selling_price_cents', round(item.price * 100)::bigint,
      'batch_number', batch_ref,
      'expiry_date', null
    ));

    purchase_id := public.record_supplier_purchase(
      client_id,
      supplier_id,
      timezone('Asia/Colombo', now())::date,
      invoice_ref,
      'DEMO DATA: separate sample receipt for testing purchase history.',
      purchase_lines
    );
    grn_lines := jsonb_build_array(jsonb_build_object(
      'item_id', item.id,
      'batch_number', batch_ref,
      'expiry_date', null
    ));
    perform public.complete_supplier_grn(
      purchase_id,
      invoice_ref,
      'DEMO / test data',
      'Illustrative sample stock receipt.',
      grn_lines
    );
  end loop;
end $$;

-- Review the exact demo stock and the unpaid sample invoices this script added.
select category.name as category, item.name as item,
       item.stock_quantity as stock_on_hand, item.price as selling_price
from thalarana_demo_stock seed
join public.categories category
  on lower(trim(category.name)) = lower(trim(seed.category))
join lateral (
  select candidate.name, candidate.stock_quantity, candidate.price
  from public.items candidate
  where candidate.category_id = category.id
    and lower(trim(candidate.name)) = lower(trim(seed.item_name))
  order by candidate.id limit 1
) item on true
order by category.name, item.name;

select purchase.purchase_number, purchase.supplier_invoice,
       purchase.purchase_date, supplier.name as supplier,
       purchase.total_amount as demo_payable_lkr
from public.supplier_purchases purchase
join public.suppliers supplier on supplier.id = purchase.supplier_id
where purchase.client_purchase_id in (
  '90000000-0000-4000-8000-000000000001',
  '90000000-0000-4000-8000-000000000002',
  '90000000-0000-4000-8000-000000000003',
  '90000000-0000-4000-8000-000000000101',
  '90000000-0000-4000-8000-000000000102',
  '90000000-0000-4000-8000-000000000103'
)
order by purchase.purchase_date desc, purchase.purchase_number desc;

commit;
