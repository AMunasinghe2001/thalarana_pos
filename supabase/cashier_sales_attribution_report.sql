-- Record who created each authenticated order and report sales by staff member.
-- Apply after split_payments.sql and backend_role_security.sql.
begin;

alter table public.orders
  add column if not exists created_by uuid references auth.users(id) on delete set null;
create index if not exists orders_created_by_created_at_idx
  on public.orders(created_by, created_at desc)
  where status = 'completed';

create or replace function public.assign_order_creator()
returns trigger language plpgsql security invoker set search_path = public, auth as $$
begin
  if tg_op = 'INSERT' then
    new.created_by := auth.uid();
  else
    new.created_by := old.created_by;
  end if;
  return new;
end;
$$;

drop trigger if exists orders_assign_creator on public.orders;
create trigger orders_assign_creator
  before insert or update of created_by on public.orders
  for each row execute function public.assign_order_creator();
revoke all on function public.assign_order_creator() from public, anon, authenticated;

drop function if exists public.get_cashier_sales_report(date,date);
create function public.get_cashier_sales_report(p_start date, p_end date)
returns table(
  cashier_id uuid,
  order_count bigint,
  gross_sales_cents bigint,
  discount_cents bigint,
  net_sales_cents bigint,
  cash_cents bigint,
  card_cents bigint,
  transfer_cents bigint,
  lanka_qr_cents bigint,
  other_cents bigint
) language plpgsql stable security invoker set search_path = public as $$
begin
  if p_start is null or p_end is null or p_end < p_start
    or p_end - p_start > 3660 then
    raise exception 'Choose a valid cashier sales report range';
  end if;

  return query
  with selected as (
    select o.id, o.created_by, o.payment_method, o.total_amount,
      coalesce(o.discount_amount, 0) as discount_amount
    from public.orders o
    where o.status = 'completed'
      and (o.created_at at time zone 'Asia/Colombo')::date between p_start and p_end
  ), split_totals as (
    select payment.order_id,
      sum(payment.amount_cents) filter (where payment.payment_method = 'cash') as cash_cents,
      sum(payment.amount_cents) filter (where payment.payment_method = 'card') as card_cents,
      sum(payment.amount_cents) filter (where payment.payment_method = 'transfer') as transfer_cents,
      sum(payment.amount_cents) filter (where payment.payment_method = 'lanka_qr') as lanka_qr_cents
    from public.order_payments payment
    join selected on selected.id = payment.order_id
    group by payment.order_id
  )
  select selected.created_by,
    count(*)::bigint,
    round(sum(selected.total_amount + selected.discount_amount) * 100)::bigint,
    round(sum(selected.discount_amount) * 100)::bigint,
    round(sum(selected.total_amount) * 100)::bigint,
    coalesce(sum(case
      when selected.payment_method = 'cash' then round(selected.total_amount * 100)
      when selected.payment_method = 'split' then coalesce(split.cash_cents, 0)
      else 0 end), 0)::bigint,
    coalesce(sum(case
      when selected.payment_method = 'card' then round(selected.total_amount * 100)
      when selected.payment_method = 'split' then coalesce(split.card_cents, 0)
      else 0 end), 0)::bigint,
    coalesce(sum(case
      when selected.payment_method = 'transfer' then round(selected.total_amount * 100)
      when selected.payment_method = 'split' then coalesce(split.transfer_cents, 0)
      else 0 end), 0)::bigint,
    coalesce(sum(case
      when selected.payment_method = 'lanka_qr' then round(selected.total_amount * 100)
      when selected.payment_method = 'split' then coalesce(split.lanka_qr_cents, 0)
      else 0 end), 0)::bigint,
    coalesce(sum(case
      when selected.payment_method not in ('cash','card','transfer','lanka_qr','split')
        then round(selected.total_amount * 100)
      else 0 end), 0)::bigint
  from selected
  left join split_totals split on split.order_id = selected.id
  group by selected.created_by
  order by net_sales_cents desc, selected.created_by;
end;
$$;

revoke all on function public.get_cashier_sales_report(date,date)
  from public, anon;
grant execute on function public.get_cashier_sales_report(date,date)
  to authenticated;
notify pgrst, 'reload schema';
commit;
