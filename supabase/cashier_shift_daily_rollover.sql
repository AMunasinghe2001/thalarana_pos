-- Apply after cashier_shift_24h_rollover.sql. Replaces the 24-hour timer with
-- the next Asia/Colombo midnight. The drawer then offers Open shift for the
-- new business day. A first cash transaction can open it automatically.
begin;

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

  -- On first deployment, older clients may already have saved cash entries
  -- after midnight. Keep those entries in the closing tally rather than
  -- leaving cash outside every shift.
  if exists (select 1 from public.orders
      where status = 'completed' and payment_method = 'cash'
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

-- Sales made after midnight must not go into yesterday's drawer. If the
-- cashier has not manually opened today's shift, the first cash write opens
-- one with yesterday's expected cash as its starting balance.
create or replace function public.lock_cashier_shift_ledger()
returns trigger language plpgsql security invoker set search_path = public as $$
declare
  v_cash_write boolean := false;
  v_previous public.cashier_shifts%rowtype;
begin
  perform public.rollover_cashier_shift();
  if TG_TABLE_NAME = 'orders' then
    v_cash_write := new.status = 'completed' and new.payment_method = 'cash';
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

grant execute on function public.rollover_cashier_shift() to anon, authenticated;
notify pgrst, 'reload schema';
commit;
