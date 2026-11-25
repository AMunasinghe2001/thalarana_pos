-- Apply after unpaid_bills.sql to allow phone takeaway orders to be saved
-- before the customer arrives and pays.
begin;
alter table public.unpaid_bills drop constraint if exists unpaid_bills_order_type_check;
alter table public.unpaid_bills add constraint unpaid_bills_order_type_check
  check (order_type in ('takeaway', 'dining', 'party'));
commit;
