-- DEMO ONLY: two idempotent supplier-return scenarios.
-- A) A case return is applied immediately to an existing unpaid bill.
-- B) A case return remains pending, then is applied to the next stock purchase.
-- Do not run against restaurant production data.
-- Apply after sample_data.sql, sample_suppliers_data.sql,
-- supplier_purchase_stock_conversion.sql and supplier_returns.sql.
begin;

do $$
declare
  v_water_500 uuid;
  v_water_1l uuid;
  v_initial_purchase uuid;
  v_demo_supplier constant uuid :=
    '10000000-0000-4000-8000-000000000004'::uuid;
  v_existing_bill_return constant uuid :=
    '60000000-0000-4000-8000-000000000002'::uuid;
  v_carry_return constant uuid :=
    '60000000-0000-4000-8000-000000000003'::uuid;
  v_initial_purchase_client constant uuid :=
    '70000000-0000-4000-8000-000000000001'::uuid;
  v_next_purchase_client constant uuid :=
    '70000000-0000-4000-8000-000000000002'::uuid;
begin
  if to_regprocedure(
    'public.record_supplier_stock_return(uuid,uuid,date,text,jsonb)'
  ) is null or to_regprocedure(
    'public.get_supplier_pending_return_credit(uuid)'
  ) is null then
    raise exception 'Run the latest supplier_returns.sql first';
  end if;

  select id into v_water_500 from public.items
    where name = 'Bottled Water 500ml' and stock_quantity is not null
    order by created_at, id limit 1;
  select id into v_water_1l from public.items
    where name = 'Bottled Water 1L' and stock_quantity is not null
    order by created_at, id limit 1;
  if v_water_500 is null or v_water_1l is null then
    raise exception 'Tracked demo water items are missing; run sample_data.sql';
  end if;

  -- DEMO A: Freshway already has an unpaid sample bill, so this Rs. 1,800
  -- case-return credit is applied to that bill immediately.
  update public.supplier_purchase_items
    set item_id = v_water_500,
        description = 'Bottled Water 500ml',
        purchase_unit = 'case',
        units_per_purchase_unit = 12,
        stock_units = 120
    where id = '40000000-0000-4000-8000-000000000003'::uuid;

  if not exists (
    select 1 from public.supplier_returns
    where client_return_id = v_existing_bill_return
  ) then
    if (select stock_quantity from public.items where id = v_water_500) < 12 then
      raise exception 'Demo Bottled Water 500ml stock needs at least 12 units';
    end if;
    perform public.record_supplier_stock_return(
      v_existing_bill_return,
      '10000000-0000-4000-8000-000000000001'::uuid,
      current_date - 1,
      'DEMO A: one water case returned and applied to an existing unpaid bill',
      jsonb_build_array(jsonb_build_object(
        'item_id', v_water_500,
        'quantity', 1,
        'purchase_unit', 'case',
        'units_per_purchase_unit', 12,
        'stock_units', 12,
        'unit_credit_cents', 180000
      ))
    );
  end if;

  -- DEMO B supplier: the initial stock invoice is paid before the return.
  insert into public.suppliers
    (id, name, contact_name, phone, email, address, note, is_active)
  values
    (v_demo_supplier, 'Demo Credit Carry Supplier', 'Demo Accounts',
     '070 000 0004', 'credit-demo@example.test', 'Demo only',
     'Shows a return credit carried to the next stock purchase', true)
  on conflict (id) do update set is_active = true;

  perform public.record_supplier_purchase(
    v_initial_purchase_client,
    v_demo_supplier,
    current_date - 3,
    'DEMO-PAID-001',
    'DEMO B: initial stock bill, paid in full before the return',
    jsonb_build_array(jsonb_build_object(
      'description', 'Bottled Water 1L',
      'item_id', v_water_1l,
      'quantity', 2,
      'purchase_unit', 'case',
      'units_per_purchase_unit', 12,
      'stock_units', 24,
      'unit_cost_cents', 120000
    ))
  );

  select id into v_initial_purchase from public.supplier_purchases
    where client_purchase_id = v_initial_purchase_client;
  if not exists (
    select 1 from public.supplier_payments
    where purchase_id = v_initial_purchase
  ) then
    perform public.record_supplier_payment(
      v_initial_purchase,
      240000,
      'bank_transfer',
      current_date - 3,
      'DEMO B: initial stock invoice paid in full'
    );
  end if;

  -- With no outstanding bill, this Rs. 1,200 return credit stays pending.
  if not exists (
    select 1 from public.supplier_returns
    where client_return_id = v_carry_return
  ) then
    perform public.record_supplier_stock_return(
      v_carry_return,
      v_demo_supplier,
      current_date - 2,
      'DEMO B: one case returned before the next delivery',
      jsonb_build_array(jsonb_build_object(
        'item_id', v_water_1l,
        'quantity', 1,
        'purchase_unit', 'case',
        'units_per_purchase_unit', 12,
        'stock_units', 12,
        'unit_credit_cents', 120000
      ))
    );
  end if;

  -- The insert trigger applies the pending Rs. 1,200 credit to this next bill.
  perform public.record_supplier_purchase(
    v_next_purchase_client,
    v_demo_supplier,
    current_date - 1,
    'DEMO-NEXT-002',
    'DEMO B: next stock invoice receives the pending return credit',
    jsonb_build_array(jsonb_build_object(
      'description', 'Bottled Water 1L',
      'item_id', v_water_1l,
      'quantity', 3,
      'purchase_unit', 'case',
      'units_per_purchase_unit', 12,
      'stock_units', 36,
      'unit_cost_cents', 120000
    ))
  );
end $$;

commit;

-- Expected evidence for both return scenarios.
select supplier.name as supplier,
       supplier_return.return_number,
       supplier_return.note,
       supplier_return.total_amount as return_credit,
       coalesce(sum(application.amount),0) as applied_credit,
       supplier_return.total_amount - coalesce(sum(application.amount),0)
         as pending_credit,
       string_agg(
         'Purchase #' || purchase.purchase_number || ' = Rs. ' ||
           application.amount,
         ', ' order by purchase.purchase_number
       ) as applied_to
from public.supplier_returns supplier_return
join public.suppliers supplier on supplier.id = supplier_return.supplier_id
left join public.supplier_return_credit_applications application
  on application.return_id = supplier_return.id
left join public.supplier_purchases purchase
  on purchase.id = application.purchase_id
where supplier_return.client_return_id in (
  '60000000-0000-4000-8000-000000000002'::uuid,
  '60000000-0000-4000-8000-000000000003'::uuid
)
group by supplier.name, supplier_return.id,
  supplier_return.return_number, supplier_return.note,
  supplier_return.total_amount
order by supplier.name;

select supplier.name as supplier,
       purchase.purchase_number,
       purchase.supplier_invoice,
       purchase.total_amount as gross_total,
       coalesce(sum(application.amount),0) as return_credit_applied,
       coalesce((select sum(payment.amount)
         from public.supplier_payments payment
         where payment.purchase_id = purchase.id),0) as paid,
       purchase.total_amount
         - coalesce(sum(application.amount),0)
         - coalesce((select sum(payment.amount)
             from public.supplier_payments payment
             where payment.purchase_id = purchase.id),0) as net_due
from public.supplier_purchases purchase
join public.suppliers supplier on supplier.id = purchase.supplier_id
left join public.supplier_return_credit_applications application
  on application.purchase_id = purchase.id
where purchase.client_purchase_id in (
  '70000000-0000-4000-8000-000000000001'::uuid,
  '70000000-0000-4000-8000-000000000002'::uuid
)
group by supplier.name, purchase.id, purchase.purchase_number,
  purchase.supplier_invoice, purchase.total_amount
order by purchase.purchase_number;
