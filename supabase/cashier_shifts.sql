-- Cashier shift reconciliation and audited cash movements.
-- Apply after business_accounts.sql, finance_categories.sql, suppliers.sql,
-- and offline_order_sync.sql. Cash drawer kick uses printer ESC/POS pin 2.
begin;

alter table public.finance_entries
  add column if not exists payment_method text;
alter table public.finance_entries
  drop constraint if exists finance_entries_payment_method_check;
alter table public.finance_entries
  add constraint finance_entries_payment_method_check
  check (payment_method is null or payment_method in ('cash','cash_drawer','card','bank_transfer','other'));

drop function if exists public.add_finance_entry(date,text,bigint,text,text,uuid);
create or replace function public.add_finance_entry(
  p_date date, p_type text, p_amount_cents bigint, p_category text,
  p_note text default '', p_request_id uuid default gen_random_uuid(),
  p_payment_method text default 'other'
) returns uuid language plpgsql security invoker set search_path = public as $$
declare v_id uuid;
begin
  if p_request_id is null or p_date is null or p_type is null or p_type not in ('income','expense')
    or p_amount_cents is null or p_amount_cents <= 0 or p_amount_cents > 999999999999
    or p_category is null or length(btrim(p_category)) not between 1 and 80
    or length(coalesce(p_note,'')) > 300
    or (p_type = 'expense' and coalesce(p_payment_method,'') not in ('cash','cash_drawer','card','bank_transfer','other')) then
    raise exception 'Invalid income/expense entry';
  end if;
  if not exists (select 1 from public.finance_categories c
    where c.entry_type = p_type and c.is_active and lower(c.name) = lower(btrim(p_category))) then
    raise exception 'Choose an active category for this entry type';
  end if;
  insert into public.finance_entries(request_id, entry_date, entry_type, amount, category, note, payment_method)
    values(p_request_id, p_date, p_type, p_amount_cents::numeric / 100,
      btrim(p_category), btrim(coalesce(p_note,'')),
      case when p_type = 'expense' then p_payment_method else null end)
    on conflict (request_id) do nothing returning id into v_id;
  if v_id is null then
    select id into v_id from public.finance_entries where request_id = p_request_id
      and entry_date = p_date and entry_type = p_type and amount = p_amount_cents::numeric / 100
      and category = btrim(p_category) and note = btrim(coalesce(p_note,''))
      and payment_method is not distinct from case when p_type = 'expense' then p_payment_method else null end;
    if v_id is null then raise exception 'This save may already exist with different details. Refresh history before retrying'; end if;
  end if;
  return v_id;
end $$;

create table if not exists public.cashier_shifts (
  id uuid primary key default gen_random_uuid(),
  opened_at timestamptz not null default now(),
  opened_by uuid null,
  opening_cash_cents bigint not null check (opening_cash_cents >= 0),
  closed_at timestamptz null,
  closed_by uuid null,
  actual_cash_cents bigint null check (actual_cash_cents is null or actual_cash_cents >= 0),
  expected_cash_cents bigint null,
  variance_cents bigint null,
  check ((closed_at is null and actual_cash_cents is null)
      or (closed_at is not null and actual_cash_cents is not null))
);
create unique index if not exists cashier_shifts_one_open_idx
  on public.cashier_shifts ((true)) where closed_at is null;
create index if not exists cashier_shifts_opened_at_idx
  on public.cashier_shifts(opened_at desc);

create table if not exists public.cash_drawer_movements (
  id uuid primary key default gen_random_uuid(),
  shift_id uuid not null references public.cashier_shifts(id) on delete restrict,
  movement_type text not null check (movement_type in ('paid_in','paid_out')),
  amount_cents bigint not null check (amount_cents > 0),
  reason text not null check (length(btrim(reason)) between 1 and 120),
  created_at timestamptz not null default now(),
  created_by uuid null
);
create index if not exists cash_drawer_movements_shift_idx
  on public.cash_drawer_movements(shift_id, created_at);

-- Serialize every cash-affecting write with close, so a checkout, cash expense,
-- supplier payment or drawer movement cannot slip into the tally mid-close.
create or replace function public.lock_cashier_shift_ledger()
returns trigger language plpgsql security invoker set search_path = public as $$
begin
  perform pg_advisory_xact_lock(hashtextextended('thalarana_cashier_shift_ledger', 0));
  return new;
end $$;
drop trigger if exists cashier_shifts_ledger_orders on public.orders;
create trigger cashier_shifts_ledger_orders before insert or update of total_amount, payment_method, status
  on public.orders for each row execute function public.lock_cashier_shift_ledger();
drop trigger if exists cashier_shifts_ledger_finance on public.finance_entries;
create trigger cashier_shifts_ledger_finance before insert or update of entry_type, amount, voided_at, payment_method
  on public.finance_entries for each row execute function public.lock_cashier_shift_ledger();
drop trigger if exists cashier_shifts_ledger_supplier_payments on public.supplier_payments;
create trigger cashier_shifts_ledger_supplier_payments before insert on public.supplier_payments
  for each row execute function public.lock_cashier_shift_ledger();
drop trigger if exists cashier_shifts_ledger_movements on public.cash_drawer_movements;
create trigger cashier_shifts_ledger_movements before insert on public.cash_drawer_movements
  for each row execute function public.lock_cashier_shift_ledger();

alter table public.cashier_shifts enable row level security;
alter table public.cash_drawer_movements enable row level security;

create or replace function public._cashier_shift_totals(p_shift_id uuid, p_as_of timestamptz)
returns jsonb language sql stable security invoker set search_path = public as $$
  with shift as (
    select id, opened_at, opening_cash_cents, closed_at, actual_cash_cents,
      expected_cash_cents, variance_cents
    from public.cashier_shifts where id = p_shift_id and closed_at is null
  ), sales as (
    select coalesce(sum(round(o.total_amount * 100)::bigint),0) as cents,
      count(*)::bigint as order_count
    from public.orders o cross join shift s
    where o.status = 'completed' and o.payment_method = 'cash'
      and o.created_at >= s.opened_at and o.created_at < p_as_of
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
  ), movement as (
    select coalesce(sum(amount_cents) filter (where movement_type = 'paid_in'),0)::bigint as paid_in,
      coalesce(sum(amount_cents) filter (where movement_type = 'paid_out'),0)::bigint as paid_out
    from public.cash_drawer_movements where shift_id = p_shift_id and created_at < p_as_of
  )
  select jsonb_build_object(
    'id', s.id, 'opened_at', s.opened_at, 'closed_at', s.closed_at,
    'opening_cash_cents', s.opening_cash_cents,
    'cash_sales_cents', sales.cents,
    'cash_order_count', sales.order_count,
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

create or replace function public.get_current_cashier_shift()
returns jsonb language plpgsql stable security invoker set search_path = public as $$
declare v_id uuid; v_shift public.cashier_shifts%rowtype;
begin
  select id into v_id from public.cashier_shifts where closed_at is null limit 1;
  if v_id is not null then return public._cashier_shift_totals(v_id, now()); end if;
  select * into v_shift from public.cashier_shifts order by closed_at desc nulls last, opened_at desc limit 1;
  if not found then return null; end if;
  return jsonb_build_object(
    'id', v_shift.id, 'opened_at', v_shift.opened_at, 'closed_at', v_shift.closed_at,
    'opening_cash_cents', v_shift.opening_cash_cents, 'cash_sales_cents', 0,
    'cash_order_count', 0, 'supplier_cash_out_cents', 0, 'expense_cash_out_cents', 0,
    'paid_in_cents', 0, 'paid_out_cents', 0,
    'expected_cash_cents', v_shift.expected_cash_cents,
    'actual_cash_cents', v_shift.actual_cash_cents, 'variance_cents', v_shift.variance_cents
  );
end $$;

create or replace function public.open_cashier_shift(p_opening_cash_cents bigint)
returns uuid language plpgsql security invoker set search_path = public as $$
declare v_id uuid;
begin
  if p_opening_cash_cents is null or p_opening_cash_cents < 0 or p_opening_cash_cents > 999999999999 then
    raise exception 'Enter a valid opening cash amount';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('thalarana_cashier_shift_ledger', 0));
  insert into public.cashier_shifts(opening_cash_cents, opened_by)
    values (p_opening_cash_cents, auth.uid()) returning id into v_id;
  return v_id;
end $$;

create or replace function public.record_cash_drawer_movement(
  p_movement_type text, p_amount_cents bigint, p_reason text
) returns uuid language plpgsql security invoker set search_path = public as $$
declare v_shift uuid; v_id uuid;
begin
  if p_movement_type not in ('paid_in','paid_out') or p_amount_cents is null
    or p_amount_cents <= 0 or p_amount_cents > 999999999999
    or length(btrim(coalesce(p_reason,''))) not between 1 and 120 then
    raise exception 'Enter a valid cash movement and reason';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('thalarana_cashier_shift_ledger', 0));
  select id into v_shift from public.cashier_shifts where closed_at is null for update;
  if v_shift is null then raise exception 'Open a shift before recording drawer movements'; end if;
  insert into public.cash_drawer_movements(shift_id, movement_type, amount_cents, reason, created_by)
    values(v_shift, p_movement_type, p_amount_cents, btrim(p_reason), auth.uid()) returning id into v_id;
  return v_id;
end $$;

create or replace function public.close_cashier_shift(p_actual_cash_cents bigint)
returns jsonb language plpgsql security invoker set search_path = public as $$
declare v_shift public.cashier_shifts%rowtype; v_summary jsonb; v_expected bigint; v_closed timestamptz;
begin
  if p_actual_cash_cents is null or p_actual_cash_cents < 0 or p_actual_cash_cents > 999999999999 then
    raise exception 'Enter a valid actual cash count';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('thalarana_cashier_shift_ledger', 0));
  select * into v_shift from public.cashier_shifts where closed_at is null for update;
  if not found then raise exception 'There is no open shift to close'; end if;
  v_closed := clock_timestamp();
  v_summary := public._cashier_shift_totals(v_shift.id, v_closed);
  v_expected := (v_summary->>'expected_cash_cents')::bigint;
  update public.cashier_shifts set closed_at = v_closed, closed_by = auth.uid(),
    actual_cash_cents = p_actual_cash_cents, expected_cash_cents = v_expected,
    variance_cents = p_actual_cash_cents - v_expected
    where id = v_shift.id;
  return v_summary || jsonb_build_object('closed_at',v_closed,
    'actual_cash_cents',p_actual_cash_cents, 'variance_cents',p_actual_cash_cents - v_expected,
    'expected_cash_cents',v_expected);
end $$;

revoke all on function public._cashier_shift_totals(uuid,timestamptz) from public;
revoke all on function public.lock_cashier_shift_ledger() from public;
revoke all on function public.get_current_cashier_shift() from public;
revoke all on function public._cashier_shift_totals(uuid,timestamptz) from public;
revoke all on function public.open_cashier_shift(bigint) from public;
revoke all on function public.record_cash_drawer_movement(text,bigint,text) from public;
revoke all on function public.close_cashier_shift(bigint) from public;
grant execute on function public.get_current_cashier_shift() to anon, authenticated;
grant execute on function public._cashier_shift_totals(uuid,timestamptz) to anon, authenticated;
grant execute on function public.open_cashier_shift(bigint) to anon, authenticated;
grant execute on function public.record_cash_drawer_movement(text,bigint,text) to anon, authenticated;
grant execute on function public.close_cashier_shift(bigint) to anon, authenticated;
grant execute on function public.add_finance_entry(date,text,bigint,text,text,uuid,text) to anon, authenticated;

notify pgrst, 'reload schema';
commit;
