-- Apply after suppliers.sql, inventory.sql and stock_adjustments.sql.
-- Records supplier packaging and adds the converted individual quantity to
-- tracked stock in the same transaction. The client id makes RPC retries safe.
begin;

-- A supplier receipt increases stock. Upgrade the shared audit ledger before
-- the RPC starts writing receipt movements into it.
alter table public.stock_adjustments
  drop constraint if exists stock_adjustments_reason_check;
alter table public.stock_adjustments
  add constraint stock_adjustments_reason_check check (reason in (
    'damaged','expired','lost','other','supplier_return','supplier_purchase'
  ));
alter table public.stock_adjustments
  drop constraint if exists stock_adjustments_check;
alter table public.stock_adjustments
  drop constraint if exists stock_adjustments_movement_check;
alter table public.stock_adjustments
  add constraint stock_adjustments_movement_check check (
    (reason = 'supplier_purchase' and stock_before + quantity = stock_after)
    or
    (reason <> 'supplier_purchase' and stock_before - quantity = stock_after)
  );

alter table public.supplier_purchases
  add column if not exists client_purchase_id uuid;
create unique index if not exists supplier_purchases_client_purchase_idx
  on public.supplier_purchases(client_purchase_id)
  where client_purchase_id is not null;

alter table public.supplier_purchase_items
  add column if not exists item_id uuid references public.items(id) on delete restrict;
alter table public.supplier_purchase_items
  add column if not exists purchase_unit text;
alter table public.supplier_purchase_items
  add column if not exists units_per_purchase_unit integer;
alter table public.supplier_purchase_items
  add column if not exists stock_units integer;
alter table public.supplier_purchase_items
  add column if not exists inner_unit text;
alter table public.supplier_purchase_items
  add column if not exists inner_units_per_purchase_unit integer;
alter table public.supplier_purchase_items
  add column if not exists base_units_per_inner_unit integer;
alter table public.supplier_purchase_items
  add column if not exists selling_price numeric(10,2);
alter table public.supplier_purchase_items
  add column if not exists free_stock_units integer not null default 0;
alter table public.supplier_purchase_items
  drop constraint if exists supplier_purchase_items_free_stock_units_check;
alter table public.supplier_purchase_items
  add constraint supplier_purchase_items_free_stock_units_check
    check (free_stock_units between 0 and 1000000);
alter table public.stock_adjustments
  add column if not exists source_purchase_item_id uuid
    references public.supplier_purchase_items(id) on delete restrict;
create unique index if not exists stock_adjustments_supplier_purchase_item_idx
  on public.stock_adjustments(source_purchase_item_id)
  where source_purchase_item_id is not null;
update public.supplier_purchase_items line
set selling_price = inventory.price
from public.items inventory
where inventory.id = line.item_id and line.selling_price is null;

-- Older installations have one pooled price batch without a supplier source.
-- Link it to the most recent matching supplier receipt as a visible legacy
-- choice. New receipts below are linked exactly and are never inferred.
do $$
begin
  if to_regclass('public.item_stock_price_batches') is not null then
    execute 'alter table public.item_stock_price_batches add column if not exists supplier_purchase_item_id uuid references public.supplier_purchase_items(id) on delete restrict';
    execute 'alter table public.item_stock_price_batches add column if not exists supplier_source_inferred boolean not null default false';
    execute $backfill$
      with source as (
        select batch.id as batch_id, (
          select line.id
          from public.supplier_purchase_items line
          join public.supplier_purchases purchase on purchase.id=line.purchase_id
          where line.item_id=batch.item_id
            and coalesce(line.selling_price,batch.selling_price)=batch.selling_price
          order by purchase.purchase_date desc,purchase.created_at desc,line.id desc
          limit 1
        ) as purchase_item_id
        from public.item_stock_price_batches batch
        where batch.supplier_purchase_item_id is null
          and batch.remaining_quantity>0
      )
      update public.item_stock_price_batches batch
      set supplier_purchase_item_id=source.purchase_item_id,
          supplier_source_inferred=true
      from source
      where batch.id=source.batch_id and source.purchase_item_id is not null
    $backfill$;
  end if;
end $$;

create index if not exists supplier_purchase_items_item_idx
  on public.supplier_purchase_items(item_id);

create or replace function public.record_supplier_purchase(
  p_client_purchase_id uuid,
  p_supplier_id uuid,
  p_purchase_date date,
  p_supplier_invoice text,
  p_note text,
  p_lines jsonb
) returns uuid language plpgsql security invoker set search_path = public as $$
declare
  v_purchase uuid;
  v_purchase_item uuid;
  v_line jsonb;
  v_item_id uuid;
  v_item_name text;
  v_quantity numeric(12,3);
  v_unit_cost numeric(12,2);
  v_purchase_unit text;
  v_units_per_purchase integer;
  v_stock_units integer;
  v_paid_stock_units integer;
  v_free_stock_units integer;
  v_inner_unit text;
  v_inner_units integer;
  v_base_units_per_inner integer;
  v_stock integer;
  v_selling_price numeric(10,2);
  v_total numeric(12,2) := 0;
  v_supplier uuid;
  v_supplier_name text;
  v_purchase_number bigint;
begin
  if p_client_purchase_id is null or p_supplier_id is null
    or p_purchase_date is null
    or length(coalesce(p_supplier_invoice,'')) > 100
    or length(coalesce(p_note,'')) > 500
    or p_lines is null or jsonb_typeof(p_lines) <> 'array'
    or jsonb_array_length(p_lines) not between 1 and 100 then
    raise exception 'Enter a supplier, purchase date and 1 to 100 purchase lines';
  end if;

  select id into v_purchase from public.supplier_purchases
    where client_purchase_id = p_client_purchase_id;
  if v_purchase is not null then return v_purchase; end if;

  select id, name into v_supplier, v_supplier_name from public.suppliers
    where id = p_supplier_id and is_active;
  if v_supplier is null then
    raise exception 'Supplier is inactive, missing, or access denied';
  end if;

  for v_line in select value from jsonb_array_elements(p_lines) loop
    v_item_id := (v_line->>'item_id')::uuid;
    v_quantity := (v_line->>'quantity')::numeric;
    v_unit_cost := ((v_line->>'unit_cost_cents')::bigint)::numeric / 100;
    v_purchase_unit := lower(btrim(coalesce(v_line->>'purchase_unit','')));
    v_units_per_purchase := (v_line->>'units_per_purchase_unit')::integer;
    v_stock_units := (v_line->>'stock_units')::integer;
    v_free_stock_units := coalesce(
      nullif(v_line->>'free_stock_units','')::integer, 0
    );
    v_paid_stock_units := v_quantity::integer * v_units_per_purchase;
    v_selling_price := case
      when nullif(v_line->>'selling_price_cents','') is null then null
      else ((v_line->>'selling_price_cents')::bigint)::numeric / 100
    end;
    v_inner_unit := nullif(lower(btrim(coalesce(v_line->>'inner_unit',''))),'');
    v_inner_units := nullif(v_line->>'inner_units_per_purchase_unit','')::integer;
    v_base_units_per_inner := nullif(v_line->>'base_units_per_inner_unit','')::integer;
    if v_item_id is null or v_quantity <= 0 or v_quantity <> trunc(v_quantity)
      or v_quantity > 1000000 or v_unit_cost <= 0 or v_unit_cost > 9999999999
      or v_purchase_unit not in ('unit','pack','case','carton','crate')
      or v_units_per_purchase <= 0 or v_units_per_purchase > 1000000
      or v_free_stock_units < 0 or v_free_stock_units > 1000000
      or v_stock_units <= 0
      or (v_selling_price is not null and (
        v_selling_price < 0 or v_selling_price > 99999999.99
      ))
      or v_stock_units <> v_paid_stock_units + v_free_stock_units then
      raise exception 'Check each item, package conversion, quantity and cost';
    end if;
    if v_inner_unit is not null and (
      v_inner_unit not in ('pack','box')
      or v_purchase_unit not in ('case','carton','crate')
      or v_inner_units is null or v_inner_units <= 0
      or v_base_units_per_inner is null or v_base_units_per_inner <= 0
      or v_units_per_purchase <> v_inner_units * v_base_units_per_inner
    ) then
      raise exception 'Check the inner package conversion';
    end if;
    v_total := v_total + round(v_quantity * v_unit_cost, 2);
  end loop;
  if v_total <= 0 or v_total > 9999999999 then
    raise exception 'Purchase total is outside the supported range';
  end if;

  insert into public.supplier_purchases
    (client_purchase_id, supplier_id, supplier_invoice, purchase_date,
     total_amount, note)
  values
    (p_client_purchase_id, p_supplier_id,
     btrim(coalesce(p_supplier_invoice,'')), p_purchase_date, v_total,
     btrim(coalesce(p_note,'')))
  on conflict (client_purchase_id) where client_purchase_id is not null
    do nothing
  returning id into v_purchase;

  if v_purchase is null then
    select id into v_purchase from public.supplier_purchases
      where client_purchase_id = p_client_purchase_id;
    return v_purchase;
  end if;

  select purchase_number into v_purchase_number
    from public.supplier_purchases where id = v_purchase;

  for v_line in select value from jsonb_array_elements(p_lines) loop
    v_item_id := (v_line->>'item_id')::uuid;
    v_quantity := (v_line->>'quantity')::numeric;
    v_unit_cost := ((v_line->>'unit_cost_cents')::bigint)::numeric / 100;
    v_purchase_unit := lower(btrim(v_line->>'purchase_unit'));
    v_units_per_purchase := (v_line->>'units_per_purchase_unit')::integer;
    v_stock_units := (v_line->>'stock_units')::integer;
    v_free_stock_units := coalesce(
      nullif(v_line->>'free_stock_units','')::integer, 0
    );
    v_inner_unit := nullif(lower(btrim(coalesce(v_line->>'inner_unit',''))),'');
    v_inner_units := nullif(v_line->>'inner_units_per_purchase_unit','')::integer;
    v_base_units_per_inner := nullif(v_line->>'base_units_per_inner_unit','')::integer;

    select name, stock_quantity, price into v_item_name, v_stock, v_selling_price
      from public.items where id = v_item_id for update;
    if not found then
      raise exception 'Inventory item not found or access denied';
    end if;
    if v_stock is null then
      raise exception 'Stock is not tracked for %', v_item_name;
    end if;
    v_selling_price := coalesce(
      case
        when nullif(v_line->>'selling_price_cents','') is null then null
        else ((v_line->>'selling_price_cents')::bigint)::numeric / 100
      end,
      v_selling_price
    );

    insert into public.supplier_purchase_items
      (purchase_id, item_id, description, quantity, purchase_unit,
       units_per_purchase_unit, stock_units, free_stock_units,
       unit_cost, subtotal,
       inner_unit, inner_units_per_purchase_unit, base_units_per_inner_unit,
       selling_price)
    values
      (v_purchase, v_item_id, v_item_name, v_quantity, v_purchase_unit,
       v_units_per_purchase, v_stock_units, v_free_stock_units, v_unit_cost,
       round(v_quantity * v_unit_cost, 2), v_inner_unit, v_inner_units,
       v_base_units_per_inner, v_selling_price)
    returning id into v_purchase_item;

    update public.items
      set stock_quantity = stock_quantity + v_stock_units,
          price = case when stock_quantity = 0 then v_selling_price else price end
      where id = v_item_id and stock_quantity is not null;
    if not found then raise exception 'Stock update was denied'; end if;

    insert into public.stock_adjustments
      (item_id, item_name, quantity, reason, note, stock_before, stock_after,
       source_purchase_item_id)
    values
      (v_item_id, v_item_name, v_stock_units, 'supplier_purchase',
       concat(
         'Supplier purchase #', v_purchase_number,
         ' · ', v_supplier_name,
         ' · ', v_quantity, ' ', v_purchase_unit,
         case when v_quantity = 1 then '' else 's' end,
         ' × ', v_units_per_purchase,
         case when v_free_stock_units = 0 then ''
           else ' · +' || v_free_stock_units || ' free' end,
         case when btrim(coalesce(p_supplier_invoice, '')) = '' then ''
           else ' · Invoice ' || btrim(p_supplier_invoice) end
       ),
       v_stock, v_stock + v_stock_units, v_purchase_item);

    -- The price-batch migration may be installed after this supplier
    -- migration, so use a guarded dynamic insert. Once installed, every
    -- received supplier quantity becomes its own printed-price FIFO batch.
    if to_regclass('public.item_stock_price_batches') is not null then
      execute $batch$
        insert into public.item_stock_price_batches(
          item_id, received_quantity, remaining_quantity, selling_price,
          supplier_purchase_item_id
        ) values ($1, $2, $2, $3, $4)
      $batch$ using v_item_id, v_stock_units, v_selling_price, v_purchase_item;
      perform public.refresh_item_fifo_price(v_item_id);
    end if;
  end loop;

  return v_purchase;
end $$;

-- PostgreSQL cannot change a RETURNS TABLE row shape with CREATE OR REPLACE.
-- Drop the previous signature first so this migration remains rerunnable when
-- new fields are added to the history response.
drop function if exists public.get_supplier_purchase_history(uuid,date,date);

create or replace function public.get_supplier_purchase_history(
  p_supplier_id uuid,
  p_start date default null,
  p_end date default null
)
returns table(
  id uuid, purchase_number bigint, supplier_invoice text, purchase_date date,
  total_cents bigint, paid_cents bigint, balance_cents bigint, note text,
  lines jsonb, payments jsonb, created_at timestamptz
)
language plpgsql stable security invoker set search_path = public as $$
begin
  if (p_start is null) <> (p_end is null)
    or (p_start is not null and (p_end < p_start or p_end - p_start > 3660)) then
    raise exception 'Choose a valid supplier history date range (maximum 10 years)';
  end if;
  return query
  select p.id, p.purchase_number, p.supplier_invoice, p.purchase_date,
    round(p.total_amount * 100)::bigint,
    round(coalesce((select sum(pay.amount) from public.supplier_payments pay
      where pay.purchase_id = p.id),0) * 100)::bigint,
    round((p.total_amount - coalesce((select sum(pay.amount)
      from public.supplier_payments pay where pay.purchase_id = p.id),0))
      * 100)::bigint,
    p.note,
    coalesce((select jsonb_agg(jsonb_build_object(
      'item_id', line.item_id,
      'description', line.description,
      'quantity', line.quantity,
      'purchase_unit', coalesce(line.purchase_unit, 'unit'),
      'units_per_purchase_unit', coalesce(line.units_per_purchase_unit, 1),
      'stock_units', line.stock_units,
      'free_stock_units', coalesce(line.free_stock_units, 0),
      'inner_unit', line.inner_unit,
      'inner_units_per_purchase_unit', line.inner_units_per_purchase_unit,
      'base_units_per_inner_unit', line.base_units_per_inner_unit,
      'selling_price_cents', round(coalesce(line.selling_price, 0) * 100)::bigint,
      'unit_cost_cents', round(line.unit_cost * 100)::bigint,
      'subtotal_cents', round(line.subtotal * 100)::bigint
    ) order by line.id) from public.supplier_purchase_items line
      where line.purchase_id = p.id), '[]'::jsonb),
    coalesce((select jsonb_agg(jsonb_build_object(
      'amount_cents', round(pay.amount * 100)::bigint,
      'payment_method', pay.payment_method, 'payment_date', pay.payment_date,
      'note', pay.note, 'created_at', pay.created_at
    ) order by pay.payment_date desc, pay.created_at desc)
      from public.supplier_payments pay where pay.purchase_id = p.id
        and (p_start is null or pay.payment_date between p_start and p_end)),
      '[]'::jsonb),
    p.created_at
  from public.supplier_purchases p
  where p.supplier_id = p_supplier_id
    and (p_start is null or p.purchase_date between p_start and p_end
      or exists (select 1 from public.supplier_payments matching_payment
        where matching_payment.purchase_id = p.id
          and matching_payment.payment_date between p_start and p_end))
  order by p.purchase_date desc, p.purchase_number desc;
end $$;

-- Conservatively repair a very recent receipt created before this audit
-- support was installed. It is safe only when this is the latest receipt for
-- the item and no sale or manual/return adjustment happened afterwards. This
-- makes an immediately reported missing event (for example purchase #13)
-- visible without inventing balances for older history.
with safe_recent_receipt as (
  select line.id as purchase_item_id, line.item_id, line.description,
    line.stock_units, inventory.stock_quantity as stock_after,
    purchase.purchase_number, purchase.supplier_invoice,
    purchase.created_at, supplier.name as supplier_name,
    line.quantity, line.purchase_unit, line.units_per_purchase_unit
  from public.supplier_purchase_items line
  join public.supplier_purchases purchase on purchase.id = line.purchase_id
  join public.suppliers supplier on supplier.id = purchase.supplier_id
  join public.items inventory on inventory.id = line.item_id
  where line.item_id is not null and line.stock_units > 0
    and purchase.created_at >= now() - interval '2 days'
    and inventory.stock_quantity >= line.stock_units
    and line.id = (
      select newest.id
      from public.supplier_purchase_items newest
      join public.supplier_purchases newest_purchase
        on newest_purchase.id = newest.purchase_id
      where newest.item_id = line.item_id
      order by newest_purchase.created_at desc, newest.id desc
      limit 1
    )
    and not exists (
      select 1 from public.stock_adjustments adjustment
      where adjustment.source_purchase_item_id = line.id
        or (adjustment.item_id = line.item_id
          and adjustment.created_at > purchase.created_at)
    )
    and not exists (
      select 1
      from public.order_items order_line
      join public.orders customer_order on customer_order.id = order_line.order_id
      where order_line.item_id = line.item_id
        and customer_order.created_at > purchase.created_at
    )
)
insert into public.stock_adjustments
  (item_id, item_name, quantity, reason, note, stock_before, stock_after,
   source_purchase_item_id, created_at)
select receipt.item_id, receipt.description, receipt.stock_units,
  'supplier_purchase',
  concat(
    'Supplier purchase #', receipt.purchase_number,
    ' · ', receipt.supplier_name,
    ' · ', receipt.quantity, ' ', receipt.purchase_unit,
    case when receipt.quantity = 1 then '' else 's' end,
    ' × ', receipt.units_per_purchase_unit,
    case when btrim(coalesce(receipt.supplier_invoice, '')) = '' then ''
      else ' · Invoice ' || btrim(receipt.supplier_invoice) end,
    ' · Recovered audit event'
  ),
  receipt.stock_after - receipt.stock_units, receipt.stock_after,
  receipt.purchase_item_id, receipt.created_at
from safe_recent_receipt receipt
on conflict (source_purchase_item_id) where source_purchase_item_id is not null
  do nothing;

grant execute on function public.record_supplier_purchase(
  uuid,uuid,date,text,text,jsonb
) to anon, authenticated;
grant execute on function public.get_supplier_purchase_history(uuid,date,date)
  to anon, authenticated;

notify pgrst, 'reload schema';
commit;
