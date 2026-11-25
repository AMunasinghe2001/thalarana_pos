-- Apply after cash_tender.sql and item_modifiers.sql.
begin;

create table if not exists public.unpaid_bills (
  id uuid primary key,
  created_at timestamptz not null default now(),
  order_type text not null check (order_type in ('dining', 'party')),
  items jsonb not null,
  display_items jsonb not null,
  discount_amount numeric(10,2) not null check (discount_amount >= 0),
  total_amount numeric(10,2) not null check (total_amount >= 0)
);

alter table public.unpaid_bills enable row level security;
grant select, insert, delete on public.unpaid_bills to anon, authenticated;
drop policy if exists unpaid_bills_access_dev on public.unpaid_bills;
create policy unpaid_bills_access_dev on public.unpaid_bills
  for all to anon, authenticated using (true) with check (true);

create or replace function public.settle_unpaid_bill(
  p_bill_id uuid, p_payment_method text, p_cash_received_cents bigint default null
) returns integer language plpgsql security invoker set search_path = public as $$
declare
  v_bill public.unpaid_bills%rowtype;
  v_number integer;
begin
  select * into v_bill from public.unpaid_bills where id = p_bill_id for update;
  if not found then raise exception 'Unpaid bill was already settled or is missing'; end if;
  if p_payment_method = 'cash' then
    v_number := public.checkout_order_with_cash(
      p_bill_id, p_payment_method, v_bill.items, v_bill.order_type,
      v_bill.discount_amount, p_cash_received_cents);
  elsif p_payment_method in ('card', 'transfer') and p_cash_received_cents is null then
    v_number := public.checkout_order(
      p_bill_id, p_payment_method, v_bill.items, v_bill.order_type,
      v_bill.discount_amount);
  else
    raise exception 'Invalid payment details';
  end if;
  delete from public.unpaid_bills where id = p_bill_id;
  return v_number;
end;
$$;

grant execute on function public.settle_unpaid_bill(uuid,text,bigint) to anon, authenticated;
notify pgrst, 'reload schema';
commit;
