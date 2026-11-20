-- DEVELOPMENT ONLY for the current login-bypassed app.
-- This exposes sales and permits ledger entries/voids to public-key callers.
-- Apply after business_accounts.sql; replace with staff-only policies in production.
begin;
grant usage on schema public to anon, authenticated;
grant select on public.orders, public.finance_entries to anon, authenticated;
grant insert on public.finance_entries to anon, authenticated;
grant update (voided_at) on public.finance_entries to anon, authenticated;
grant select, insert, update (is_active) on public.finance_categories to anon, authenticated;
grant execute on function public.get_business_report(date, date, text) to anon, authenticated;
grant execute on function public.add_finance_entry(date, text, bigint, text, text, uuid) to anon, authenticated;
grant execute on function public.void_finance_entry(uuid) to anon, authenticated;
grant execute on function public.list_finance_categories(text) to anon, authenticated;
grant execute on function public.save_finance_category(text, text) to anon, authenticated;
grant execute on function public.set_finance_category_active(uuid, boolean) to anon, authenticated;
drop policy if exists thalarana_report_orders_read_dev on public.orders;
create policy thalarana_report_orders_read_dev on public.orders for select to anon, authenticated using (true);
drop policy if exists thalarana_finance_read_dev on public.finance_entries;
create policy thalarana_finance_read_dev on public.finance_entries for select to anon, authenticated using (true);
drop policy if exists thalarana_finance_insert_dev on public.finance_entries;
create policy thalarana_finance_insert_dev on public.finance_entries for insert to anon, authenticated with check (true);
drop policy if exists thalarana_finance_void_dev on public.finance_entries;
create policy thalarana_finance_void_dev on public.finance_entries for update to anon, authenticated using (voided_at is null) with check (voided_at is not null);
drop policy if exists thalarana_finance_categories_read_dev on public.finance_categories;
create policy thalarana_finance_categories_read_dev on public.finance_categories for select to anon, authenticated using (true);
drop policy if exists thalarana_finance_categories_insert_dev on public.finance_categories;
create policy thalarana_finance_categories_insert_dev on public.finance_categories for insert to anon, authenticated with check (true);
drop policy if exists thalarana_finance_categories_update_dev on public.finance_categories;
create policy thalarana_finance_categories_update_dev on public.finance_categories for update to anon, authenticated using (true) with check (true);
commit;
-- Remove these *_dev policies and anonymous grants when restoring staff login.
-- Existing restrictive policies can still deny access; review pg_policies.
