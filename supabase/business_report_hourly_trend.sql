-- ============================================================================
-- 1. Update get_business_report to accurately support hourly buckets ('hour')
-- ============================================================================
begin;

create or replace function public.get_business_report(p_start date, p_end date, p_bucket text default 'day')
returns jsonb language plpgsql security invoker set search_path = public as $$
declare v_report jsonb;
begin
  if p_start is null or p_end is null or p_end < p_start or p_end - p_start > 3660
    or p_bucket is null or p_bucket not in ('hour','day','month') then
    raise exception 'Choose a valid report period (maximum 10 years)';
  end if;

  with sales as (
    select
      total_amount,
      discount_amount,
      coalesce(order_type,'takeaway') as order_type,
      payment_method,
      (created_at at time zone 'Asia/Colombo')::date as business_date,
      date_trunc('hour', created_at at time zone 'Asia/Colombo') as business_hour
    from public.orders
    where status = 'completed'
      and created_at >= (p_start::timestamp at time zone 'Asia/Colombo')
      and created_at < ((p_end + 1)::timestamp at time zone 'Asia/Colombo')
  ),
  entries as (
    select
      *,
      date_trunc('hour', coalesce(created_at at time zone 'Asia/Colombo', entry_date::timestamp)) as entry_hour
    from public.finance_entries
    where entry_date between p_start and p_end
  ),
  totals as (
    select
      count(*) as order_count,
      coalesce(sum(total_amount),0) as sales,
      coalesce(sum(discount_amount),0) as discount
    from sales
  ),
  ledger_totals as (
    select
      coalesce(sum(amount) filter(where entry_type = 'income' and voided_at is null),0) as income,
      coalesce(sum(amount) filter(where entry_type = 'expense' and voided_at is null),0) as expense,
      count(*) as entry_count
    from entries
  ),
  events as (
    select
      case when p_bucket = 'hour' then business_hour else business_date::timestamp end as bucket_ts,
      total_amount as sales,
      0::numeric as income,
      0::numeric as expense,
      1::bigint as order_count
    from sales
    union all
    select
      case when p_bucket = 'hour' then entry_hour else entry_date::timestamp end as bucket_ts,
      0,
      case when entry_type = 'income' then amount else 0 end,
      case when entry_type = 'expense' then amount else 0 end,
      0::bigint
    from entries
    where voided_at is null
  ),
  buckets as (
    select generate_series(
      case when p_bucket = 'hour'
        then p_start::timestamp + interval '6 hours'
        else date_trunc(p_bucket, p_start::timestamp)
      end,
      case when p_bucket = 'hour'
        then p_end::timestamp + interval '23 hours'
        else date_trunc(p_bucket, p_end::timestamp)
      end,
      case when p_bucket = 'hour' then interval '1 hour'
           when p_bucket = 'month' then interval '1 month'
           else interval '1 day' end
    ) as bucket_ts
  ),
  trend as (
    select
      b.bucket_ts,
      coalesce(sum(e.sales), 0) as sales,
      coalesce(sum(e.income), 0) as income,
      coalesce(sum(e.expense), 0) as expense,
      coalesce(sum(e.order_count), 0)::bigint as order_count
    from buckets b
    left join events e on e.bucket_ts = b.bucket_ts
    group by b.bucket_ts
  )
  select jsonb_build_object(
    'order_count', t.order_count,
    'sales_cents', round(t.sales * 100)::bigint,
    'discount_cents', round(t.discount * 100)::bigint,
    'income_cents', round(l.income * 100)::bigint,
    'expense_cents', round(l.expense * 100)::bigint,
    'net_cents', round((t.sales + l.income - l.expense) * 100)::bigint,
    'entry_count', l.entry_count,
    'order_types', (
      select coalesce(jsonb_agg(to_jsonb(x)), '[]'::jsonb) from (
        select order_type as label, count(*) as count, round(sum(total_amount)*100)::bigint as amount_cents
        from sales group by order_type order by order_type
      ) x
    ),
    'payments', (
      select coalesce(jsonb_agg(to_jsonb(x)), '[]'::jsonb) from (
        select payment_method as label, count(*) as count, round(sum(total_amount)*100)::bigint as amount_cents
        from sales group by payment_method order by payment_method
      ) x
    ),
    'incomes', (
      select coalesce(
        jsonb_agg(to_jsonb(x) order by x.amount_cents desc, x.label),
        '[]'::jsonb
      ) from (
        select coalesce(nullif(btrim(category),''),'Other income') as label,
          count(*)::bigint as count,
          round(sum(amount)*100)::bigint as amount_cents
        from entries
        where entry_type='income' and voided_at is null
        group by coalesce(nullif(btrim(category),''),'Other income')
        order by amount_cents desc, label
        limit 8
      ) x
    ),
    'expenses', (
      select coalesce(
        jsonb_agg(to_jsonb(x) order by x.amount_cents desc, x.label),
        '[]'::jsonb
      ) from (
        select coalesce(nullif(btrim(category),''),'Other expense') as label,
          count(*)::bigint as count,
          round(sum(amount)*100)::bigint as amount_cents
        from entries
        where entry_type='expense' and voided_at is null
        group by coalesce(nullif(btrim(category),''),'Other expense')
        order by amount_cents desc, label
        limit 8
      ) x
    ),
    'trend', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'date', case when p_bucket = 'hour'
                     then to_char(bucket_ts, 'YYYY-MM-DD"T"HH24:MI:SS')
                     else to_char(bucket_ts::date, 'YYYY-MM-DD')
                end,
        'sales_cents', round(sales*100)::bigint,
        'income_cents', round(income*100)::bigint,
        'expense_cents', round(expense*100)::bigint,
        'order_count', order_count
      ) order by bucket_ts),'[]'::jsonb) from trend
    ),
    'entries', (
      select coalesce(jsonb_agg(to_jsonb(x) order by x.entry_date desc, x.created_at desc, x.id), '[]'::jsonb) from (
        select id, entry_date, entry_type, round(amount*100)::bigint as amount_cents, category, note, created_at, voided_at
        from entries order by entry_date desc, created_at desc, id limit 100
      ) x
    )
  ) into v_report
  from totals t cross join ledger_totals l;

  return v_report;
end $$;

notify pgrst, 'reload schema';

commit;
