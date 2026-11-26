-- DEVELOPMENT ONLY for the current login-bypassed POS.
-- Allows publishable-key callers to maintain supplier profiles and ledger rows.
-- Apply after suppliers.sql. Replace all anonymous permissions with authenticated
-- staff policies before deploying this application to a shop.
begin;
grant usage on schema public to anon, authenticated;
grant select, insert on public.suppliers to anon, authenticated;
grant update (name, contact_name, phone, email, address, note, is_active, updated_at)
  on public.suppliers to anon, authenticated;
grant select, insert on public.supplier_purchases to anon, authenticated;
grant update (note) on public.supplier_purchases to anon, authenticated;
grant select, insert on public.supplier_purchase_items to anon, authenticated;
grant select, insert on public.supplier_payments to anon, authenticated;
grant usage, select on sequence public.supplier_purchases_purchase_number_seq
  to anon, authenticated;

drop policy if exists thalarana_suppliers_read_dev on public.suppliers;
create policy thalarana_suppliers_read_dev on public.suppliers
  for select to anon, authenticated using (true);
drop policy if exists thalarana_suppliers_insert_dev on public.suppliers;
create policy thalarana_suppliers_insert_dev on public.suppliers
  for insert to anon, authenticated with check (true);
drop policy if exists thalarana_suppliers_update_dev on public.suppliers;
create policy thalarana_suppliers_update_dev on public.suppliers
  for update to anon, authenticated using (true) with check (true);

drop policy if exists thalarana_supplier_purchases_read_dev on public.supplier_purchases;
create policy thalarana_supplier_purchases_read_dev on public.supplier_purchases
  for select to anon, authenticated using (true);
drop policy if exists thalarana_supplier_purchases_insert_dev on public.supplier_purchases;
create policy thalarana_supplier_purchases_insert_dev on public.supplier_purchases
  for insert to anon, authenticated with check (true);
drop policy if exists thalarana_supplier_purchases_update_dev on public.supplier_purchases;
create policy thalarana_supplier_purchases_update_dev on public.supplier_purchases
  for update to anon, authenticated using (true) with check (true);

drop policy if exists thalarana_supplier_purchase_items_read_dev on public.supplier_purchase_items;
create policy thalarana_supplier_purchase_items_read_dev on public.supplier_purchase_items
  for select to anon, authenticated using (true);
drop policy if exists thalarana_supplier_purchase_items_insert_dev on public.supplier_purchase_items;
create policy thalarana_supplier_purchase_items_insert_dev on public.supplier_purchase_items
  for insert to anon, authenticated with check (true);

drop policy if exists thalarana_supplier_payments_read_dev on public.supplier_payments;
create policy thalarana_supplier_payments_read_dev on public.supplier_payments
  for select to anon, authenticated using (true);
drop policy if exists thalarana_supplier_payments_insert_dev on public.supplier_payments;
create policy thalarana_supplier_payments_insert_dev on public.supplier_payments
  for insert to anon, authenticated with check (true);

grant execute on function public.save_supplier(uuid,text,text,text,text,text,text)
  to anon, authenticated;
grant execute on function public.set_supplier_active(uuid,boolean)
  to anon, authenticated;
grant execute on function public.record_supplier_purchase(uuid,date,text,text,jsonb)
  to anon, authenticated;
grant execute on function public.record_supplier_purchase(uuid,uuid,date,text,text,jsonb)
  to anon, authenticated;
grant execute on function public.record_supplier_payment(uuid,bigint,text,date,text)
  to anon, authenticated;
grant execute on function public.get_suppliers() to anon, authenticated;
grant execute on function public.get_supplier_purchase_history(uuid,date,date)
  to anon, authenticated;
commit;

-- Remove temporary policies and anonymous privileges when installing staff auth.
-- Drop the policies listed above, revoke table/sequence/function grants from anon,
-- then grant only the required RPC executions and table access to the staff role.
