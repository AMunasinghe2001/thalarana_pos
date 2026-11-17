-- DEMO financial history, not real sales. Run after business_accounts.sql.
-- Uses existing menu prices. Inserts about 13 months of historical orders and
-- sample expenses/income. Never deducts physical stock or changes existing rows.
-- Re-running skips existing demo records. All records are tagged for cleanup.
begin;
select pg_advisory_xact_lock(782164310);
alter table public.orders add column if not exists demo_batch text;
alter table public.finance_entries add column if not exists demo_batch text;

create temporary table report_demo_config on commit drop as
select 'thalarana_accounts_demo_v1'::text as batch,
  (now() at time zone 'Asia/Colombo')::date as today;

create temporary table report_demo_items on commit drop as
with catalog as (
  select i.id, i.price, case
    when lower(c.name) like '%beverage%' or lower(c.name) like '%drink%' then 'drink'
    when lower(c.name) like '%dessert%' then 'dessert'
    else 'food' end as kind
  from public.items i join public.categories c on c.id = i.category_id
  where i.is_available = true and i.price > 0
    and lower(c.name) not like '%cigarette%'
), numbered as (
  select *, row_number() over (partition by kind order by id)::integer as slot from catalog
)
select * from numbered;

do $$ begin
  if not exists(select 1 from report_demo_items where kind = 'food') then
    raise exception 'Create menu food items first (or run sample_data.sql), then seed report data';
  end if;
end $$;

create temporary table report_demo_days on commit drop as
select d::date as date, (d::date - date '2020-01-01') as day_number,
  8 + ((d::date - date '2020-01-01') % 9) + case when extract(isodow from d) in (6,7) then 4 else 0 end as order_count
from report_demo_config cfg,
  generate_series((cfg.today - interval '13 months')::date::timestamp, cfg.today::timestamp, interval '1 day') d;

create temporary table report_demo_orders on commit drop as
select md5('thalarana-accounts-v1/order/' || d.date || '/' || n)::uuid as id,
  d.date, n, cfg.batch,
  case when n % 10 = 0 then 'party' when n % 3 = 0 then 'dining' else 'takeaway' end as order_type,
  case when n % 10 < 7 then 'cash' when n % 10 < 9 then 'card' else 'transfer' end as payment_method,
  case when n = 9 and d.day_number % 4 = 0 then 'cancelled' else 'completed' end as status,
  case when d.date = cfg.today then
    (d.date::timestamp at time zone 'Asia/Colombo')
      + (now() - (d.date::timestamp at time zone 'Asia/Colombo')) * (n::double precision / (d.order_count + 1))
    else (d.date + time '10:30' + n * interval '27 minutes') at time zone 'Asia/Colombo'
  end as created_at
from report_demo_days d cross join report_demo_config cfg
cross join lateral generate_series(1, d.order_count) n;

-- One meal line, optional drink and optional dessert; party portions are larger.
create temporary table report_demo_lines on commit drop as
select md5('thalarana-accounts-v1/line/' || o.id || '/' || requested.line_slot)::uuid as id,
  o.id as order_id, item.id as item_id, requested.quantity,
  item.price as unit_price, (requested.quantity * item.price)::numeric(10,2) as subtotal
from report_demo_orders o
cross join lateral (values
  (1, 'food', case when o.order_type = 'party' then 6 + o.n % 5 else 1 + o.n % 2 end, true),
  (2, 'drink', case when o.order_type = 'party' then 6 else 1 + o.n % 2 end, o.n % 3 <> 0),
  (3, 'dessert', case when o.order_type = 'party' then 4 else 1 end, o.n % 4 = 0)
) requested(line_slot, kind, quantity, include_line)
join lateral (
  select i.* from report_demo_items i where i.kind = requested.kind
    order by ((i.slot + o.n + extract(day from o.date)::integer) %
      (select count(*)::integer from report_demo_items where kind = requested.kind)), i.id limit 1
) item on requested.include_line;

create temporary table report_demo_totals on commit drop as
select o.id, sum(l.subtotal)::numeric(10,2) as gross,
  case when o.order_type = 'party' then round(sum(l.subtotal) * 0.10, 2)
    when o.n % 5 = 0 then least(50, sum(l.subtotal)) else 0 end::numeric(10,2) as discount
from report_demo_orders o join report_demo_lines l on l.order_id = o.id group by o.id, o.n, o.order_type;

do $$ begin
  if exists(select 1 from report_demo_orders d join public.orders o on o.id = d.id
    where o.demo_batch is distinct from d.batch) then
    raise exception 'Demo identifier conflicts with an existing non-demo order; no data added';
  end if;
end $$;

-- Only new orders receive lines; reruns cannot modify a previously seeded bill.
create temporary table report_demo_new_orders on commit drop as
with inserted as (
  insert into public.orders(id, total_amount, discount_amount, payment_method, status, order_type, created_at, demo_batch)
    select o.id, t.gross - t.discount, t.discount, o.payment_method, o.status, o.order_type, o.created_at, o.batch
    from report_demo_orders o join report_demo_totals t on t.id = o.id
    on conflict (id) do nothing returning id
)
select id from inserted;

insert into public.order_items(id, order_id, item_id, quantity, unit_price, subtotal)
select l.id, l.order_id, l.item_id, l.quantity, l.unit_price, l.subtotal
from report_demo_lines l join report_demo_new_orders n on n.id = l.order_id;

create temporary table report_demo_entries on commit drop as
select md5('thalarana-accounts-v1/entry/' || d.date || '/' || sample.code)::uuid as id,
  md5('thalarana-accounts-v1/request/' || d.date || '/' || sample.code)::uuid as request_id,
  d.date as entry_date, sample.type as entry_type, sample.amount::numeric(12,2) as amount,
  sample.category, '[DEMO] ' || sample.note as note, cfg.batch,
  case when d.date = cfg.today then now() else (d.date + time '18:00') at time zone 'Asia/Colombo' end as created_at,
  case when sample.code = 'void-example' then now() else null end::timestamptz as voided_at
from report_demo_days d cross join report_demo_config cfg
cross join lateral (values
  ('food-purchases', 'expense', 4500 + (d.day_number % 8) * 500, 'Food & ingredient purchases', 'Rice, vegetables, chicken and spices received', true),
  ('delivery-income', 'income', 350 + (d.day_number % 6) * 100, 'Delivery service income', 'Delivery fees outside the POS food bill', true),
  ('transport', 'expense', 500 + (d.day_number % 4) * 100, 'Transport', 'Market trip and supply collection', d.day_number % 2 = 0),
  ('beverage-purchases', 'expense', 6500 + (d.day_number % 4) * 1000, 'Beverage purchases', 'Bottled water and soft drink restock', extract(isodow from d.date) = 2),
  ('gas', 'expense', 4800, 'Cooking gas', 'Kitchen gas refill', extract(day from d.date) in (5,20)),
  ('electricity', 'expense', 16500, 'Electricity', 'Monthly electricity bill', extract(day from d.date) = 12),
  ('water', 'expense', 3200, 'Water', 'Monthly water bill', extract(day from d.date) = 15),
  ('rent', 'expense', 45000, 'Rent', 'Monthly shop rental', extract(day from d.date) = 1),
  ('salary', 'expense', 85000, 'Staff salaries', 'Monthly staff wages', extract(day from d.date) = 28),
  ('service-income', 'income', 1800, 'Event service income', 'Separate service charge, not the party food bill', extract(isodow from d.date) = 6),
  ('void-example', 'expense', 1250, 'Transport correction', 'Voided duplicate entry example; excluded from totals', d.day_number % 17 = 0)
) sample(code, type, amount, category, note, include_entry)
where sample.include_entry;

do $$ begin
  if exists(select 1 from report_demo_entries d join public.finance_entries f on f.id = d.id
    where f.demo_batch is distinct from d.batch) then
    raise exception 'Demo identifier conflicts with an existing non-demo ledger entry';
  end if;
end $$;

insert into public.finance_entries(id, request_id, entry_date, entry_type, amount, category, note, created_at, voided_at, demo_batch)
select id, request_id, entry_date, entry_type, amount, category, note, created_at, voided_at, batch
from report_demo_entries on conflict (id) do nothing;

-- Verify the new bills before committing. Any failure rolls back the entire seed.
do $$ begin
  if exists (
    select 1 from public.orders o join report_demo_new_orders n on n.id = o.id
    join public.order_items l on l.order_id = o.id group by o.id
    having sum(l.subtotal) <> max(o.total_amount + o.discount_amount)
  ) then raise exception 'Demo bill totals do not match their line items'; end if;
end $$;

select cfg.batch as demo_batch, min(o.created_at at time zone 'Asia/Colombo')::date as first_day,
  max(o.created_at at time zone 'Asia/Colombo')::date as last_day,
  count(*) as demo_orders, count(*) filter(where o.status = 'completed') as completed_orders,
  (select count(*) from public.finance_entries where demo_batch = cfg.batch) as ledger_entries
from report_demo_config cfg join public.orders o on o.demo_batch = cfg.batch group by cfg.batch;

-- Shows the same Today summary as the app (including any pre-existing real data).
select public.get_business_report(today, today, 'day') as today_report from report_demo_config;
commit;
