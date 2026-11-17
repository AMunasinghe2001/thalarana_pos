-- OPTIONAL CLEANUP ONLY. Do not run while you still want to view demo reports.
-- Removes only the explicitly tagged financial demo batch, never menu or stock.
begin;
select pg_advisory_xact_lock(782164310);
delete from public.order_items where order_id in (
  select id from public.orders where demo_batch = 'thalarana_accounts_demo_v1'
);
delete from public.orders where demo_batch = 'thalarana_accounts_demo_v1';
delete from public.finance_entries where demo_batch = 'thalarana_accounts_demo_v1';
commit;
-- Existing real records, menu, stock, identities and receipt sequence are preserved.
