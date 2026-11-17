-- Daily sales summary, not a destructive shift reset or a cash reconciliation.
-- Requires existing orders SELECT grants/RLS policies. No table data is changed.
begin;
create or replace function public.get_daily_sales_summary(
  p_date date default (now() at time zone 'Asia/Colombo')::date
) returns jsonb
language plpgsql security invoker set search_path = public as $$
declare v_result jsonb;
begin
  if p_date is null then raise exception 'Select a valid business date'; end if;
  with sales as (
    select total_amount,
      case lower(btrim(coalesce(payment_method,'')))
        when 'cash' then 'cash' when 'card' then 'card' when 'transfer' then 'transfer' else 'other' end as payment,
      case lower(btrim(coalesce(order_type,'')))
        when 'takeaway' then 'takeaway' when 'dining' then 'dining' when 'party' then 'party' else 'other' end as type
    from public.orders where status = 'completed'
      and created_at >= (p_date::timestamp at time zone 'Asia/Colombo')
      and created_at < ((p_date + 1)::timestamp at time zone 'Asia/Colombo')
  ), payments as (
    select kind as label, count(s.payment) as order_count,
      round(coalesce(sum(s.total_amount),0)*100)::bigint as amount_cents
    from (values ('cash'),('card'),('transfer'),('other')) dimensions(kind)
    left join sales s on s.payment = kind group by kind
  ), types as (
    select kind as label, count(s.type) as order_count,
      round(coalesce(sum(s.total_amount),0)*100)::bigint as amount_cents
    from (values ('takeaway'),('dining'),('party'),('other')) dimensions(kind)
    left join sales s on s.type = kind group by kind
  )
  select jsonb_build_object(
    'business_date', p_date, 'timezone', 'Asia/Colombo',
    'grand_total_cents', round(coalesce(sum(total_amount),0)*100)::bigint,
    'order_count', count(*),
    'payments', (select jsonb_agg(to_jsonb(p) order by label) from payments p),
    'order_types', (select jsonb_agg(to_jsonb(t) order by label) from types t)
  ) into v_result from sales;
  return v_result;
end $$;
grant execute on function public.get_daily_sales_summary(date) to anon, authenticated;
notify pgrst, 'reload schema';
commit;
-- SECURITY INVOKER means existing orders RLS still applies. If login is bypassed,
-- the report-read development policy from business_accounts_access_development.sql
-- is needed (it exposes sales to public-key callers). Use staff-only access in production.
