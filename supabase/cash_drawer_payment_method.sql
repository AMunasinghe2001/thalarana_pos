-- Apply after the current supplier, finance and cashier-shift migrations.
-- `cash` means cash paid from outside the till (for example, owner's pocket).
-- Only `cash_drawer` is included in physical till reconciliation.
begin;

alter table public.supplier_payments
  drop constraint if exists supplier_payments_payment_method_check;
alter table public.supplier_payments
  add constraint supplier_payments_payment_method_check
  check (payment_method in ('cash', 'cash_drawer', 'bank_transfer', 'card'));

alter table public.finance_entries
  drop constraint if exists finance_entries_payment_method_check;
alter table public.finance_entries
  add constraint finance_entries_payment_method_check
  check (payment_method is null or payment_method in
    ('cash', 'cash_drawer', 'card', 'bank_transfer', 'other'));

create or replace function public.add_finance_entry(
  p_date date, p_type text, p_amount_cents bigint, p_category text,
  p_note text default '', p_request_id uuid default gen_random_uuid(),
  p_payment_method text default 'other'
) returns uuid language plpgsql security invoker set search_path = public as $$
declare v_id uuid;
begin
  if p_request_id is null or p_date is null or p_type not in ('income','expense')
    or p_amount_cents is null or p_amount_cents <= 0 or p_amount_cents > 999999999999
    or p_category is null or length(btrim(p_category)) not between 1 and 80
    or length(coalesce(p_note,'')) > 300
    or (p_type = 'expense' and coalesce(p_payment_method,'') not in
      ('cash','cash_drawer','card','bank_transfer','other')) then
    raise exception 'Invalid income/expense entry';
  end if;
  if not exists (select 1 from public.finance_categories c
    where c.entry_type = p_type and c.is_active
      and lower(c.name) = lower(btrim(p_category))) then
    raise exception 'Choose an active category for this entry type';
  end if;
  insert into public.finance_entries
    (request_id, entry_date, entry_type, amount, category, note, payment_method)
  values (p_request_id, p_date, p_type, p_amount_cents::numeric / 100,
    btrim(p_category), btrim(coalesce(p_note,'')),
    case when p_type = 'expense' then p_payment_method else null end)
  on conflict (request_id) do nothing returning id into v_id;
  if v_id is null then
    select id into v_id from public.finance_entries
    where request_id = p_request_id and entry_date = p_date and entry_type = p_type
      and amount = p_amount_cents::numeric / 100 and category = btrim(p_category)
      and note = btrim(coalesce(p_note,''))
      and payment_method is not distinct from
        case when p_type = 'expense' then p_payment_method else null end;
    if v_id is null then
      raise exception 'This save may already exist with different details. Refresh history before retrying';
    end if;
  end if;
  return v_id;
end $$;

create or replace function public.record_supplier_payment(
  p_purchase_id uuid, p_amount_cents bigint, p_payment_method text,
  p_payment_date date, p_note text
) returns uuid language plpgsql security invoker set search_path = public as $$
declare
  v_total numeric(12,2); v_paid numeric(12,2); v_returned numeric(12,2);
  v_applied_credit numeric(12,2); v_payment uuid; v_supplier_name text; v_invoice text;
begin
  if p_purchase_id is null or p_amount_cents is null or p_amount_cents <= 0
    or p_amount_cents > 999999999999 or p_payment_date is null
    or p_payment_method not in ('cash','cash_drawer','bank_transfer','card')
    or length(coalesce(p_note,'')) > 300 then
    raise exception 'Enter a valid supplier payment';
  end if;
  select p.total_amount, s.name, p.supplier_invoice
    into v_total, v_supplier_name, v_invoice
    from public.supplier_purchases p join public.suppliers s on s.id = p.supplier_id
    where p.id = p_purchase_id for update of p;
  if not found then raise exception 'Purchase not found or payment access denied'; end if;
  select coalesce(sum(amount),0) into v_paid from public.supplier_payments
    where purchase_id = p_purchase_id;
  select coalesce(sum(total_amount),0) into v_returned from public.supplier_returns
    where purchase_id = p_purchase_id;
  select coalesce(sum(amount),0) into v_applied_credit
    from public.supplier_return_credit_applications where purchase_id = p_purchase_id;
  if p_amount_cents::numeric / 100 > v_total - v_paid - v_returned - v_applied_credit then
    raise exception 'Payment exceeds the outstanding supplier balance';
  end if;
  insert into public.supplier_payments
    (purchase_id, amount, payment_method, payment_date, note)
  values (p_purchase_id, p_amount_cents::numeric / 100, p_payment_method,
    p_payment_date, btrim(coalesce(p_note,''))) returning id into v_payment;
  insert into public.finance_entries
    (entry_date, entry_type, amount, category, note, supplier_payment_id)
  values (p_payment_date, 'expense', p_amount_cents::numeric / 100,
    'Supplier payment', concat_ws(' · ', 'Supplier: ' || v_supplier_name,
      nullif('Invoice ' || nullif(v_invoice,''), 'Invoice '),
      nullif(btrim(coalesce(p_note,'')),'')), v_payment);
  return v_payment;
end $$;

-- `cash` was the only choice before this migration, so it remains external
-- cash. Existing payments/expenses are consequently no longer deducted from
-- the drawer; no historical rows need to be rewritten.
create or replace function public._cashier_shift_totals(p_shift_id uuid, p_as_of timestamptz)
returns jsonb language sql stable security invoker set search_path = public as $$
  with shift as (
    select id, opened_at, opening_cash_cents, closed_at, actual_cash_cents,
      expected_cash_cents, variance_cents
    from public.cashier_shifts where id = p_shift_id
  ), sales as (
    select coalesce(sum(cents),0)::bigint as cents, count(distinct order_id)::bigint as order_count
    from (
      select o.id as order_id, round(o.total_amount * 100)::bigint as cents
      from public.orders o cross join shift s
      where o.status = 'completed' and o.payment_method = 'cash'
        and o.created_at >= s.opened_at and o.created_at < p_as_of
      union all
      select o.id, p.amount_cents from public.order_payments p join public.orders o on o.id = p.order_id
      cross join shift s where o.status = 'completed' and o.payment_method = 'split'
        and p.payment_method = 'cash' and o.created_at >= s.opened_at and o.created_at < p_as_of
    ) lines
  ), supplier_out as (
    select coalesce(sum(round(p.amount * 100)::bigint),0) as cents
    from public.supplier_payments p cross join shift s
    where p.payment_method = 'cash_drawer' and p.created_at >= s.opened_at and p.created_at < p_as_of
  ), expense_out as (
    select coalesce(sum(round(e.amount * 100)::bigint),0) as cents
    from public.finance_entries e cross join shift s
    where e.entry_type = 'expense' and e.voided_at is null and e.supplier_payment_id is null
      and e.payment_method = 'cash_drawer' and e.created_at >= s.opened_at and e.created_at < p_as_of
      and not exists (select 1 from public.cash_drawer_movements m
        where m.finance_entry_id = e.id and m.shift_id = s.id)
  ), movement as (
    select coalesce(sum(amount_cents) filter (where movement_type = 'paid_in'),0)::bigint as paid_in,
      coalesce(sum(amount_cents) filter (where movement_type = 'paid_out'),0)::bigint as paid_out
    from public.cash_drawer_movements where shift_id = p_shift_id and created_at < p_as_of
  ) select jsonb_build_object(
    'id',s.id,'opened_at',s.opened_at,'closed_at',s.closed_at,
    'opening_cash_cents',s.opening_cash_cents,'cash_sales_cents',sales.cents,
    'cash_order_count',sales.order_count,'supplier_cash_out_cents',supplier_out.cents,
    'expense_cash_out_cents',expense_out.cents,'paid_in_cents',movement.paid_in,
    'paid_out_cents',movement.paid_out,'expected_cash_cents',coalesce(s.expected_cash_cents,
      s.opening_cash_cents + sales.cents + movement.paid_in - movement.paid_out
        - supplier_out.cents - expense_out.cents),'actual_cash_cents',s.actual_cash_cents,
    'variance_cents',s.variance_cents)
  from shift s cross join sales cross join supplier_out cross join expense_out cross join movement;
$$;

-- Do not open or extend a physical shift for ordinary/external cash.
create or replace function public.lock_cashier_shift_ledger()
returns trigger language plpgsql security invoker set search_path = public as $$
declare
  v_cash_write boolean := false;
  v_previous public.cashier_shifts%rowtype;
begin
  perform public.rollover_cashier_shift();
  if TG_TABLE_NAME = 'orders' then
    v_cash_write := new.status = 'completed' and (
      new.payment_method = 'cash' or (new.payment_method = 'split' and exists (
        select 1 from public.order_payments p
        where p.order_id = new.id and p.payment_method = 'cash')));
  elsif TG_TABLE_NAME = 'finance_entries' then
    v_cash_write := new.entry_type = 'expense'
      and new.payment_method = 'cash_drawer' and new.voided_at is null;
  elsif TG_TABLE_NAME = 'supplier_payments' then
    v_cash_write := new.payment_method = 'cash_drawer';
  elsif TG_TABLE_NAME = 'cash_drawer_movements' then
    v_cash_write := true;
  end if;
  if v_cash_write and not exists (
    select 1 from public.cashier_shifts where closed_at is null
  ) then
    select * into v_previous from public.cashier_shifts
      order by closed_at desc nulls last, opened_at desc limit 1;
    if found and v_previous.auto_closed and
       (v_previous.opened_at at time zone 'Asia/Colombo')::date <
       (clock_timestamp() at time zone 'Asia/Colombo')::date then
      insert into public.cashier_shifts(opening_cash_cents, opened_by)
        values (greatest(v_previous.expected_cash_cents, 0), auth.uid());
    end if;
  end if;
  return new;
end $$;

grant execute on function public.add_finance_entry(date,text,bigint,text,text,uuid,text)
  to anon, authenticated;
grant execute on function public.record_supplier_payment(uuid,bigint,text,date,text)
  to anon, authenticated;
grant execute on function public._cashier_shift_totals(uuid,timestamptz)
  to anon, authenticated;
notify pgrst, 'reload schema';
commit;
