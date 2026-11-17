-- Apply once in Supabase SQL Editor. The transaction is atomic: an exception
-- rolls back both the order header and all of its lines.
create or replace function public.checkout_order(
  p_payment_method text,
  p_items jsonb
) returns integer
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_order_id uuid;
  v_order_number integer;
  v_total numeric(10,2);
begin
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'An order must contain at least one item';
  end if;

  select sum((line->>'quantity')::integer * (line->>'unit_price')::numeric)::numeric(10,2)
    into v_total from jsonb_array_elements(p_items) line
    where (line->>'quantity')::integer > 0 and (line->>'unit_price')::numeric >= 0;

  if v_total is null then raise exception 'Invalid order lines'; end if;

  insert into public.orders(total_amount, payment_method, status)
  values (v_total, coalesce(nullif(p_payment_method, ''), 'cash'), 'completed')
  returning id, order_number into v_order_id, v_order_number;

  insert into public.order_items(order_id, item_id, quantity, unit_price, subtotal)
  select v_order_id, (line->>'item_id')::uuid, (line->>'quantity')::integer,
         (line->>'unit_price')::numeric(10,2),
         ((line->>'quantity')::integer * (line->>'unit_price')::numeric)::numeric(10,2)
    from jsonb_array_elements(p_items) line;

  return v_order_number;
end;
$$;
