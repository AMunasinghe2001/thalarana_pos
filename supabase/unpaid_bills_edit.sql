-- Apply after unpaid_bills_order_numbers.sql and unpaid_bills_pending.sql.
begin;
alter table public.unpaid_bills
  add column if not exists revision integer not null default 0,
  add column if not exists updated_at timestamptz not null default now();
grant update (order_type, items, display_items, discount_amount, total_amount, revision, updated_at)
  on public.unpaid_bills to anon, authenticated;
notify pgrst, 'reload schema';
commit;
