-- Run in SQL Editor after checkout_order.sql. All reporting days are Sri Lankan dates.
begin;
create table if not exists public.finance_entries (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null default gen_random_uuid(),
  entry_date date not null,
  entry_type text not null check (entry_type in ('income', 'expense')),
  amount numeric(12,2) not null check (amount > 0),
  category text not null check (length(btrim(category)) between 1 and 80),
  note text not null default '' check (length(note) <= 300),
  created_at timestamptz not null default now(),
  voided_at timestamptz
);
alter table public.finance_entries enable row level security;
alter table public.finance_entries add column if not exists request_id uuid not null default gen_random_uuid();
create unique index if not exists finance_entries_request_id_idx on public.finance_entries(request_id);
create index if not exists finance_entries_date_idx on public.finance_entries(entry_date);
create index if not exists orders_completed_date_idx on public.orders(created_at) where status = 'completed';

drop function if exists public.add_finance_entry(date, text, bigint, text, text);
create or replace function public.add_finance_entry(
  p_date date, p_type text, p_amount_cents bigint, p_category text, p_note text default '', p_request_id uuid default gen_random_uuid()
) returns uuid language plpgsql security invoker set search_path = public as $$
declare v_id uuid;
begin
  if p_request_id is null or p_date is null or p_type is null or p_type not in ('income','expense')
    or p_amount_cents is null or p_amount_cents <= 0 or p_amount_cents > 999999999999
    or p_category is null or length(btrim(p_category)) not between 1 and 80
    or length(coalesce(p_note,'')) > 300 then raise exception 'Invalid income/expense entry'; end if;
  insert into public.finance_entries(request_id, entry_date, entry_type, amount, category, note)
    values(p_request_id, p_date, p_type, p_amount_cents::numeric / 100, btrim(p_category), btrim(coalesce(p_note,'')))
    on conflict (request_id) do nothing
    returning id into v_id;
  if v_id is null then
    select id into v_id from public.finance_entries where request_id = p_request_id
      and entry_date = p_date and entry_type = p_type and amount = p_amount_cents::numeric / 100
      and category = btrim(p_category) and note = btrim(coalesce(p_note,''));
    if v_id is null then raise exception 'This save may already exist with different details. Refresh history before retrying'; end if;
  end if;
  return v_id;
end $$;

create or replace function public.void_finance_entry(p_id uuid)
returns void language plpgsql security invoker set search_path = public as $$
declare v_count integer;
begin
  update public.finance_entries set voided_at = now() where id = p_id and voided_at is null;
  get diagnostics v_count = row_count;
  if v_count <> 1 then raise exception 'Entry already voided, not found, or access denied'; end if;
end $$;

create or replace function public.get_business_report(p_start date, p_end date, p_bucket text default 'day')
returns jsonb language plpgsql security invoker set search_path = public as $$
declare v_report jsonb;
begin
  if p_start is null or p_end is null or p_end < p_start or p_end - p_start > 3660
    or p_bucket is null or p_bucket not in ('day','month') then
    raise exception 'Choose a valid report period (maximum 10 years)';
  end if;
  with sales as (
    select total_amount, discount_amount, coalesce(order_type,'takeaway') as order_type,
      payment_method, (created_at at time zone 'Asia/Colombo')::date as business_date
    from public.orders where status = 'completed'
      and created_at >= (p_start::timestamp at time zone 'Asia/Colombo')
      and created_at < ((p_end + 1)::timestamp at time zone 'Asia/Colombo')
  ), entries as (
    select * from public.finance_entries where entry_date between p_start and p_end
  ), totals as (
    select count(*) as order_count, coalesce(sum(total_amount),0) as sales,
      coalesce(sum(discount_amount),0) as discount from sales
  ), ledger_totals as (
    select coalesce(sum(amount) filter(where entry_type = 'income' and voided_at is null),0) as income,
      coalesce(sum(amount) filter(where entry_type = 'expense' and voided_at is null),0) as expense,
      count(*) as entry_count from entries
  ), events as (
    select business_date as date, total_amount as sales, 0::numeric as income, 0::numeric as expense, 1::bigint as order_count from sales
    union all select entry_date, 0, case when entry_type = 'income' then amount else 0 end,
      case when entry_type = 'expense' then amount else 0 end, 0::bigint from entries where voided_at is null
  ), buckets as (
    select generate_series(date_trunc(p_bucket, p_start::timestamp), date_trunc(p_bucket, p_end::timestamp),
      case when p_bucket = 'month' then interval '1 month' else interval '1 day' end)::date as date
  ), trend as (
    select b.date, coalesce(sum(e.sales),0) as sales, coalesce(sum(e.income),0) as income,
      coalesce(sum(e.expense),0) as expense, coalesce(sum(e.order_count),0)::bigint as order_count
    from buckets b left join events e on date_trunc(p_bucket, e.date::timestamp)::date = b.date
    group by b.date
  )
  select jsonb_build_object(
    'order_count', t.order_count, 'sales_cents', round(t.sales * 100)::bigint,
    'discount_cents', round(t.discount * 100)::bigint,
    'income_cents', round(l.income * 100)::bigint, 'expense_cents', round(l.expense * 100)::bigint,
    'net_cents', round((t.sales + l.income - l.expense) * 100)::bigint,
    'entry_count', l.entry_count,
    'order_types', (select coalesce(jsonb_agg(to_jsonb(x)), '[]'::jsonb) from (
      select order_type as label, count(*) as count, round(sum(total_amount)*100)::bigint as amount_cents from sales group by order_type order by order_type) x),
    'payments', (select coalesce(jsonb_agg(to_jsonb(x)), '[]'::jsonb) from (
      select payment_method as label, count(*) as count, round(sum(total_amount)*100)::bigint as amount_cents from sales group by payment_method order by payment_method) x),
    'incomes', (select coalesce(jsonb_agg(to_jsonb(x) order by x.amount_cents desc, x.label), '[]'::jsonb) from (
      select coalesce(nullif(btrim(category),''),'Other income') as label,
        count(*)::bigint as count, round(sum(amount)*100)::bigint as amount_cents
      from entries where entry_type='income' and voided_at is null
      group by coalesce(nullif(btrim(category),''),'Other income')
      order by amount_cents desc, label limit 8) x),
    'expenses', (select coalesce(jsonb_agg(to_jsonb(x) order by x.amount_cents desc, x.label), '[]'::jsonb) from (
      select coalesce(nullif(btrim(category),''),'Other expense') as label,
        count(*)::bigint as count, round(sum(amount)*100)::bigint as amount_cents
      from entries where entry_type='expense' and voided_at is null
      group by coalesce(nullif(btrim(category),''),'Other expense')
      order by amount_cents desc, label limit 8) x),
    'trend', (select coalesce(jsonb_agg(jsonb_build_object('date', date, 'sales_cents', round(sales*100)::bigint,
      'income_cents', round(income*100)::bigint, 'expense_cents', round(expense*100)::bigint,
      'order_count', order_count) order by date),'[]'::jsonb) from trend),
    'entries', (select coalesce(jsonb_agg(to_jsonb(x) order by x.entry_date desc, x.created_at desc, x.id), '[]'::jsonb) from (
      select id, entry_date, entry_type, round(amount*100)::bigint as amount_cents, category, note, created_at, voided_at
      from entries order by entry_date desc, created_at desc, id limit 100) x)
  ) into v_report from totals t cross join ledger_totals l;
  return v_report;
end $$;
notify pgrst, 'reload schema';
commit;
-- SECURITY INVOKER: grant orders SELECT and finance_entries SELECT/INSERT/
-- UPDATE(voided_at) with appropriate RLS policies for your approved staff role.
