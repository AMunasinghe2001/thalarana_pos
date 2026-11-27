-- DEMO ONLY: creates one idempotent supplier return for the Freshway Cola
-- purchase. It reduces live demo Cola stock by one case and creates the linked
-- stock-adjustment event. Do not run against restaurant production data.
-- Apply after sample_data.sql, sample_suppliers_data.sql and supplier_returns.sql.
begin;

do $$
declare
  v_item uuid;
  v_purchase_item uuid := '40000000-0000-4000-8000-000000000001'::uuid;
  v_client_return uuid := '60000000-0000-4000-8000-000000000001'::uuid;
begin
  if to_regprocedure('public.record_supplier_return(uuid,uuid,date,text,jsonb)')
     is null then
    raise exception 'Run supplier_returns.sql first';
  end if;

  select id into v_item from public.items
    where name = 'Cola 400ml' and stock_quantity is not null
    order by created_at, id limit 1;
  if v_item is null then
    raise exception 'Tracked demo item Cola 400ml is missing; run sample_data.sql';
  end if;
  if not exists (
    select 1 from public.supplier_purchase_items where id = v_purchase_item
  ) then
    raise exception 'Demo Freshway purchase is missing; run sample_suppliers_data.sql';
  end if;

  update public.supplier_purchase_items
    set item_id = v_item,
        description = 'Cola 400ml',
        purchase_unit = 'case',
        units_per_purchase_unit = 24,
        stock_units = 240
    where id = v_purchase_item;

  if not exists (
    select 1 from public.supplier_returns
    where client_return_id = v_client_return
  ) then
    if (select stock_quantity from public.items where id = v_item) < 24 then
      raise exception 'Demo Cola stock must contain at least 24 bottles';
    end if;
    perform public.record_supplier_return(
      v_client_return,
      '20000000-0000-4000-8000-000000000001'::uuid,
      current_date,
      'DEMO SAMPLE: one Cola case returned due to damaged outer packaging',
      jsonb_build_array(jsonb_build_object(
        'purchase_item_id', v_purchase_item,
        'quantity', 1,
        'stock_units', 24
      ))
    );
  end if;
end $$;

commit;

select ret.return_number, ret.return_date, supplier.name as supplier,
       item.item_name, item.quantity, item.purchase_unit,
       item.stock_units, item.subtotal, ret.note
from public.supplier_returns ret
join public.suppliers supplier on supplier.id = ret.supplier_id
join public.supplier_return_items item on item.return_id = ret.id
where ret.client_return_id = '60000000-0000-4000-8000-000000000001';
