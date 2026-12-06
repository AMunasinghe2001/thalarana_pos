-- Fix payment settlement when the public POS role can create an order but
-- cannot update its order_number due to table grants/RLS. Apply in Supabase
-- SQL Editor. The original unpaid bill is retained as the stable receipt ID.
begin;

create or replace function public.settle_unpaid_bill(
  p_bill_id uuid,
  p_payment_method text,
  p_cash_received_cents bigint default null
) returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_bill public.unpaid_bills%rowtype;
  v_generated_number integer;
begin
  select * into v_bill
  from public.unpaid_bills
  where id = p_bill_id
  for update;

  if not found then
    raise exception 'Unpaid bill was already settled or is missing';
  end if;

  if p_payment_method = 'cash' then
    v_generated_number := public.checkout_order_with_cash(
      p_bill_id,
      p_payment_method,
      v_bill.items,
      v_bill.order_type,
      v_bill.discount_amount,
      p_cash_received_cents
    );
  elsif p_payment_method in ('card', 'transfer')
      and p_cash_received_cents is null then
    v_generated_number := public.checkout_order(
      p_bill_id,
      p_payment_method,
      v_bill.items,
      v_bill.order_type,
      v_bill.discount_amount
    );
  else
    raise exception 'Invalid payment details';
  end if;

  update public.orders
  set order_number = v_bill.order_number
  where client_order_id = p_bill_id
    and order_number = v_generated_number;

  if not found then
    raise exception 'Saved order number could not be confirmed';
  end if;

  delete from public.unpaid_bills where id = p_bill_id;
  return v_bill.order_number;
end;
$$;

revoke all on function public.settle_unpaid_bill(uuid, text, bigint) from public;
grant execute on function public.settle_unpaid_bill(uuid, text, bigint)
  to anon, authenticated;

notify pgrst, 'reload schema';
commit;
