-- Apply after unpaid_bills.sql. Keep fulfillment separate from payment.
begin;
alter table public.unpaid_bills add column if not exists issued_at timestamptz;
grant update (issued_at) on public.unpaid_bills to anon, authenticated;
drop policy if exists unpaid_bills_update_dev on public.unpaid_bills;
create policy unpaid_bills_update_dev on public.unpaid_bills
  for update to anon, authenticated using (true) with check (true);
notify pgrst, 'reload schema';
commit;
