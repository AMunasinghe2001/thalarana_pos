-- Development only while the app bypasses Supabase sign-in.
-- Apply after cash_tender.sql. Public-key clients can alter cash tender data
-- with these permissions; replace with authenticated staff policies for use.
begin;
grant select, update on public.orders to anon, authenticated;
grant execute on function public.correct_issued_order_with_cash(uuid,jsonb,text,text,numeric,bigint)
  to anon;
drop policy if exists cash_tender_orders_update_dev on public.orders;
create policy cash_tender_orders_update_dev on public.orders for update
  to anon, authenticated using (status = 'completed')
  with check (status = 'completed');
notify pgrst, 'reload schema';
commit;
