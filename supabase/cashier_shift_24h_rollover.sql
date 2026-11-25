-- Apply after cashier_shifts.sql, cash_drawer_finance_link.sql and
-- cashier_shift_once_per_day.sql. Run once in the Supabase SQL Editor.
begin;

alter table public.cashier_shifts
  add column if not exists auto_closed boolean not null default false;
alter table public.cashier_shifts drop constraint if exists cashier_shifts_check;
alter table public.cashier_shifts
  add constraint cashier_shifts_closure_check check (
    (closed_at is null and actual_cash_cents is null and not auto_closed)
    or (closed_at is not null and
      ((auto_closed and actual_cash_cents is null and variance_cents is null)
       or (not auto_closed and actual_cash_cents is not null)))
  );

create or replace function public.rollover_cashier_shift()
returns boolean language plpgsql security invoker set search_path = public as $$
declare
  v_shift public.cashier_shifts%rowtype;
  v_boundary timestamptz;
  v_expected bigint;
  v_changed boolean := false;
begin
  perform pg_advisory_xact_lock(hashtextextended('thalarana_cashier_shift_ledger', 0));
  loop
    select * into v_shift from public.cashier_shifts
      where closed_at is null for update;
    exit when not found or v_shift.opened_at + interval '24 hours' > clock_timestamp();
    v_boundary := v_shift.opened_at + interval '24 hours';
    v_expected := (public._cashier_shift_totals(v_shift.id, v_boundary)
      ->>'expected_cash_cents')::bigint;
    update public.cashier_shifts set closed_at = v_boundary,
      expected_cash_cents = v_expected, actual_cash_cents = null,
      variance_cents = null, auto_closed = true
      where id = v_shift.id;
    insert into public.cashier_shifts(opened_at, opening_cash_cents, opened_by)
      values (v_boundary, greatest(v_expected, 0), auth.uid());
    v_changed := true;
  end loop;
  return v_changed;
end $$;

-- Cash-affecting writes also check the boundary, so a sale after 24 hours
-- belongs to the new shift even if nobody has opened the Cash Drawer screen.
create or replace function public.lock_cashier_shift_ledger()
returns trigger language plpgsql security invoker set search_path = public as $$
begin
  perform public.rollover_cashier_shift();
  return new;
end $$;

revoke all on function public.rollover_cashier_shift() from public;
grant execute on function public.rollover_cashier_shift() to anon, authenticated;
notify pgrst, 'reload schema';
commit;
