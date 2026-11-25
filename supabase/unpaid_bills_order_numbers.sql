-- Apply after unpaid_bills.sql, unpaid_bills_takeaway.sql and cash_tender.sql.
-- Reserve a real order number when an unpaid bill is created, and retain it
-- when the bill is settled. Existing unpaid bills receive numbers here.
begin;

alter table public.unpaid_bills add column if not exists order_number integer;
do $$
declare v_sequence regclass := pg_get_serial_sequence('public.orders', 'order_number')::regclass;
begin
  if v_sequence is null then raise exception 'Order number sequence is missing'; end if;
  execute format('alter table public.unpaid_bills alter column order_number set default nextval(%L)', v_sequence::text);
  execute format('update public.unpaid_bills set order_number = nextval(%L) where order_number is null', v_sequence::text);
end $$;
alter table public.unpaid_bills alter column order_number set not null;
create unique index if not exists unpaid_bills_order_number_idx
  on public.unpaid_bills(order_number);

create or replace function public.settle_unpaid_bill(
  p_bill_id uuid, p_payment_method text, p_cash_received_cents bigint default null
) returns integer language plpgsql security invoker set search_path = public as $$
declare
  v_bill public.unpaid_bills%rowtype;
  v_generated_number integer;
begin
  select * into v_bill from public.unpaid_bills where id = p_bill_id for update;
  if not found then raise exception 'Unpaid bill was already settled or is missing'; end if;
  if p_payment_method = 'cash' then
    v_generated_number := public.checkout_order_with_cash(
      p_bill_id, p_payment_method, v_bill.items, v_bill.order_type,
      v_bill.discount_amount, p_cash_received_cents);
  elsif p_payment_method in ('card', 'transfer') and p_cash_received_cents is null then
    v_generated_number := public.checkout_order(
      p_bill_id, p_payment_method, v_bill.items, v_bill.order_type,
      v_bill.discount_amount);
  else
    raise exception 'Invalid payment details';
  end if;
  update public.orders set order_number = v_bill.order_number
    where client_order_id = p_bill_id and order_number = v_generated_number;
  if not found then raise exception 'Saved order number could not be confirmed'; end if;
  delete from public.unpaid_bills where id = p_bill_id;
  return v_bill.order_number;
end $$;

grant execute on function public.settle_unpaid_bill(uuid,text,bigint) to anon, authenticated;
notify pgrst, 'reload schema';
commit;
