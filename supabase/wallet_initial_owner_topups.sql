-- One-time owner capital deposits requested for this restaurant:
-- Rs. 50,000 + Rs. 50,000 = Rs. 100,000, both awaiting Wallet approval.
-- Run after wallet_approvals.sql. Stable source keys make this safe to rerun.
begin;

insert into public.wallet_entries(
  source_key, entry_type, source_type, amount_cents, event_date,
  title, reference, note
)
values
  ('manual-owner-topup-2026-12-07-1', 'inflow', 'owner_top_up', 5000000,
   date '2026-12-07', 'Owner top-up', 'Owner capital · deposit 1 of 2',
   'Manual account deposit · part 1 of Rs. 100,000'),
  ('manual-owner-topup-2026-12-07-2', 'inflow', 'owner_top_up', 5000000,
   date '2026-12-07', 'Owner top-up', 'Owner capital · deposit 2 of 2',
   'Manual account deposit · part 2 of Rs. 100,000')
on conflict (source_key) do nothing;

commit;
