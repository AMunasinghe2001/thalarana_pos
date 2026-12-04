-- Apply after cashier_shifts.sql, cash_drawer_finance_link.sql,
-- cashier_shift_daily_rollover.sql and split_payments.sql.
-- Closed shifts retain their saved expected/actual snapshots. This function
-- exposes their components without changing historical reconciliation.
begin;

create or replace function public._cashier_shift_totals(p_shift_id uuid, p_as_of timestamptz)
returns jsonb language sql stable security invoker set search_path = public as $$
  with shift as (
    select id, opened_at, opening_cash_cents, closed_at, actual_cash_cents,
      expected_cash_cents, variance_cents
    from public.cashier_shifts where id = p_shift_id
  ), sales as (
    select coalesce(sum(cents),0)::bigint as cents,
      count(distinct order_id)::bigint as order_count
    from (
      select o.id as order_id, round(o.total_amount * 100)::bigint as cents
      from public.orders o cross join shift s
      where o.status = 'completed' and o.payment_method = 'cash'
        and o.created_at >= s.opened_at and o.created_at < p_as_of
      union all
      select o.id as order_id, p.amount_cents as cents
      from public.order_payments p
      join public.orders o on o.id = p.order_id
      cross join shift s
      where o.status = 'completed' and o.payment_method = 'split'
        and p.payment_method = 'cash'
        and o.created_at >= s.opened_at and o.created_at < p_as_of
    ) cash_lines
  ), supplier_out as (
    select coalesce(sum(round(p.amount * 100)::bigint),0) as cents
    from public.supplier_payments p cross join shift s
    where p.payment_method = 'cash_drawer' and p.created_at >= s.opened_at and p.created_at < p_as_of
  ), expense_out as (
    select coalesce(sum(round(e.amount * 100)::bigint),0) as cents
    from public.finance_entries e cross join shift s
    where e.entry_type = 'expense' and e.voided_at is null
      and e.supplier_payment_id is null and e.payment_method = 'cash_drawer'
      and e.created_at >= s.opened_at and e.created_at < p_as_of
      and not exists (
        select 1 from public.cash_drawer_movements m
        where m.finance_entry_id = e.id and m.shift_id = s.id
      )
  ), movement as (
    select coalesce(sum(amount_cents) filter (where movement_type = 'paid_in'),0)::bigint as paid_in,
      coalesce(sum(amount_cents) filter (where movement_type = 'paid_out'),0)::bigint as paid_out
    from public.cash_drawer_movements where shift_id = p_shift_id and created_at < p_as_of
  )
  select jsonb_build_object(
    'id', s.id, 'opened_at', s.opened_at, 'closed_at', s.closed_at,
    'opening_cash_cents', s.opening_cash_cents,
    'cash_sales_cents', sales.cents, 'cash_order_count', sales.order_count,
    'supplier_cash_out_cents', supplier_out.cents,
    'expense_cash_out_cents', expense_out.cents,
    'paid_in_cents', movement.paid_in, 'paid_out_cents', movement.paid_out,
    'expected_cash_cents', coalesce(s.expected_cash_cents,
      s.opening_cash_cents + sales.cents + movement.paid_in - movement.paid_out
        - supplier_out.cents - expense_out.cents),
    'actual_cash_cents', s.actual_cash_cents, 'variance_cents', s.variance_cents
  )
  from shift s cross join sales cross join supplier_out cross join expense_out cross join movement;
$$;

-- Include already-recorded split cash when an older shift is rolled over
-- after midnight. This preserves the legacy late-entry safeguard.
create or replace function public.rollover_cashier_shift()
returns boolean language plpgsql security invoker set search_path = public as $$
declare
  v_shift public.cashier_shifts%rowtype;
  v_boundary timestamptz;
  v_expected bigint;
begin
  perform pg_advisory_xact_lock(hashtextextended('thalarana_cashier_shift_ledger', 0));
  select * into v_shift from public.cashier_shifts
    where closed_at is null for update;
  if not found then return false; end if;
  v_boundary := (((v_shift.opened_at at time zone 'Asia/Colombo')::date + 1)::timestamp
    at time zone 'Asia/Colombo');
  if v_boundary > clock_timestamp() then return false; end if;
  if exists (select 1 from public.orders
      where status = 'completed'
        and (payment_method = 'cash' or
          (payment_method = 'split' and exists (
            select 1 from public.order_payments p
            where p.order_id = orders.id and p.payment_method = 'cash'
          )))
        and created_at >= v_boundary)
    or exists (select 1 from public.supplier_payments
      where payment_method = 'cash_drawer' and created_at >= v_boundary)
    or exists (select 1 from public.finance_entries
      where entry_type = 'expense' and payment_method = 'cash_drawer'
        and created_at >= v_boundary)
    or exists (select 1 from public.cash_drawer_movements
      where shift_id = v_shift.id and created_at >= v_boundary) then
    v_boundary := clock_timestamp();
  end if;
  v_expected := (public._cashier_shift_totals(v_shift.id, v_boundary)
    ->>'expected_cash_cents')::bigint;
  update public.cashier_shifts set closed_at = v_boundary,
    expected_cash_cents = v_expected, actual_cash_cents = null,
    variance_cents = null, auto_closed = true
    where id = v_shift.id and closed_at is null;
  return true;
end $$;

-- The split checkout inserts order_payments before updating orders to 'split'.
-- That final order update is already protected by the existing ledger trigger.
-- Recognize its cash portion when opening the new business day's drawer.
create or replace function public.lock_cashier_shift_ledger()
returns trigger language plpgsql security invoker set search_path = public as $$
declare
  v_cash_write boolean := false;
  v_previous public.cashier_shifts%rowtype;
begin
  perform public.rollover_cashier_shift();
  if TG_TABLE_NAME = 'orders' then
    v_cash_write := new.status = 'completed' and (
      new.payment_method = 'cash' or
      (new.payment_method = 'split' and exists (
        select 1 from public.order_payments p
        where p.order_id = new.id and p.payment_method = 'cash'
      ))
    );
  elsif TG_TABLE_NAME = 'finance_entries' then
    v_cash_write := new.entry_type = 'expense' and new.payment_method = 'cash_drawer'
      and new.voided_at is null;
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

grant execute on function public._cashier_shift_totals(uuid,timestamptz) to anon, authenticated;
notify pgrst, 'reload schema';
commit;
