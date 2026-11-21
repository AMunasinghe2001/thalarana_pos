-- DEMO ONLY: adds clearly labelled sample stock-adjustment audit events.
-- It does NOT change items.stock_quantity. Use on a demo database only;
-- do not run against the restaurant's live operational data.
-- Requires sample_data.sql, stock_adjustments.sql and void_orders_audit.sql.
-- Safe to rerun: stable IDs make inserts idempotent.
begin;

do $$
begin
  if to_regclass('public.stock_adjustments') is null then
    raise exception 'Run stock_adjustments.sql first';
  end if;
  if to_regclass('public.items') is null then
    raise exception 'Menu items are missing; run sample_data.sql first';
  end if;
  if to_regprocedure('public.get_business_audit_log(text,integer)') is null then
    raise exception 'Run void_orders_audit.sql before seeding audit events';
  end if;
  if not exists (select 1 from public.items where name = 'Bottled Water 500ml'
                 and stock_quantity is not null)
     or not exists (select 1 from public.items where name = 'Cola 400ml'
                    and stock_quantity is not null)
     or not exists (select 1 from public.items where name = 'Ginger Beer 400ml'
                    and stock_quantity is not null)
     or not exists (select 1 from public.items where name = 'Cigarette - Single'
                    and stock_quantity is not null) then
    raise exception 'Expected tracked demo menu items are missing; run sample_data.sql first';
  end if;
end $$;

insert into public.stock_adjustments
  (id, item_id, item_name, quantity, reason, note,
   stock_before, stock_after, created_at)
select seed.id, item.id, seed.item_name, seed.quantity, seed.reason,
       seed.note, seed.stock_before, seed.stock_after, seed.created_at
from (values
  ('a4100000-0000-4000-8000-000000000001'::uuid,
   'Bottled Water 500ml', 2, 'damaged',
   'DEMO SAMPLE: bottles damaged during delivery', 48, 46,
   '2026-11-16 10:15:00+05:30'::timestamptz),
  ('a4100000-0000-4000-8000-000000000002'::uuid,
   'Cola 400ml', 3, 'expired',
   'DEMO SAMPLE: expired bottles removed from chiller', 36, 33,
   '2026-11-17 08:40:00+05:30'::timestamptz),
  ('a4100000-0000-4000-8000-000000000003'::uuid,
   'Ginger Beer 400ml', 1, 'lost',
   'DEMO SAMPLE: one bottle missing during count', 24, 23,
   '2026-11-18 21:10:00+05:30'::timestamptz),
  ('a4100000-0000-4000-8000-000000000004'::uuid,
   'Cigarette - Single', 2, 'damaged',
   'DEMO SAMPLE: damaged singles written off', 100, 98,
   '2026-11-19 16:25:00+05:30'::timestamptz),
  ('a4100000-0000-4000-8000-000000000005'::uuid,
   'Bottled Water 500ml', 1, 'other',
   'DEMO SAMPLE: bottle leaked in storage', 46, 45,
   '2026-11-20 13:05:00+05:30'::timestamptz)
) as seed(id, item_name, quantity, reason, note, stock_before, stock_after, created_at)
join lateral (
  select i.id from public.items i
  where i.name = seed.item_name and i.stock_quantity is not null
  order by i.created_at, i.id limit 1
) item on true
on conflict (id) do nothing;

-- Preview the inserted demo records. Current on-hand quantities are unchanged.
select item_name, reason, quantity, stock_before, stock_after, note, created_at
from public.stock_adjustments
where id in (
  'a4100000-0000-4000-8000-000000000001',
  'a4100000-0000-4000-8000-000000000002',
  'a4100000-0000-4000-8000-000000000003',
  'a4100000-0000-4000-8000-000000000004',
  'a4100000-0000-4000-8000-000000000005'
)
order by created_at desc;

-- To remove only these demo rows later, run:
-- delete from public.stock_adjustments where id in (
--   'a4100000-0000-4000-8000-000000000001',
--   'a4100000-0000-4000-8000-000000000002',
--   'a4100000-0000-4000-8000-000000000003',
--   'a4100000-0000-4000-8000-000000000004',
--   'a4100000-0000-4000-8000-000000000005'
-- );
commit;
