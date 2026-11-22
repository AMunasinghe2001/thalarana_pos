-- DEVELOPMENT ONLY for the current login-bypassed application.
-- Anonymous users can open/close shifts and read the shared drawer ledger.
-- Replace these grants and policies with authenticated staff/manager roles
-- before deployment. Apply after cashier_shifts.sql.
begin;
grant usage on schema public to anon, authenticated;
grant select, insert, update on public.cashier_shifts to anon, authenticated;
grant select, insert on public.cash_drawer_movements to anon, authenticated;
grant select on public.orders, public.finance_entries, public.supplier_payments to anon, authenticated;
grant execute on function public.get_current_cashier_shift() to anon, authenticated;
grant execute on function public._cashier_shift_totals(uuid,timestamptz) to anon, authenticated;
grant execute on function public.lock_cashier_shift_ledger() to anon, authenticated;
grant execute on function public.open_cashier_shift(bigint) to anon, authenticated;
grant execute on function public.record_cash_drawer_movement(text,bigint,text) to anon, authenticated;
grant execute on function public.close_cashier_shift(bigint) to anon, authenticated;
grant execute on function public.add_finance_entry(date,text,bigint,text,text,uuid,text) to anon, authenticated;

drop policy if exists thalarana_cashier_shifts_read_dev on public.cashier_shifts;
create policy thalarana_cashier_shifts_read_dev on public.cashier_shifts
  for select to anon, authenticated using (true);
drop policy if exists thalarana_cashier_shifts_insert_dev on public.cashier_shifts;
create policy thalarana_cashier_shifts_insert_dev on public.cashier_shifts
  for insert to anon, authenticated with check (true);
drop policy if exists thalarana_cashier_shifts_update_dev on public.cashier_shifts;
create policy thalarana_cashier_shifts_update_dev on public.cashier_shifts
  for update to anon, authenticated using (true) with check (true);
drop policy if exists thalarana_cash_drawer_read_dev on public.cash_drawer_movements;
create policy thalarana_cash_drawer_read_dev on public.cash_drawer_movements
  for select to anon, authenticated using (true);
drop policy if exists thalarana_cash_drawer_insert_dev on public.cash_drawer_movements;
create policy thalarana_cash_drawer_insert_dev on public.cash_drawer_movements
  for insert to anon, authenticated with check (true);
commit;
