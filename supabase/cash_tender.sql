-- Apply after offline_order_sync.sql, order_history.sql, and correct_issued_order.sql.
-- Cash tender is part of the order transaction, so a failed write rolls back
-- the sale/correction and its stock updates as well.
begin;

alter table public.orders add column if not exists cash_received_cents bigint;
alter table public.orders drop constraint if exists orders_cash_received_cents_check;
alter table public.orders add constraint orders_cash_received_cents_check
  check (cash_received_cents is null or cash_received_cents >= 0);

create or replace function public.checkout_order_with_cash(
  p_client_order_id uuid, p_payment_method text, p_items jsonb,
  p_order_type text, p_discount_amount numeric, p_cash_received_cents bigint
) returns integer language plpgsql security invoker set search_path = public as $$
declare
  v_number integer;
  v_order public.orders%rowtype;
begin
  if p_payment_method <> 'cash' or p_cash_received_cents is null
     or p_cash_received_cents < 0 then
    raise exception 'A valid cash tender is required for cash checkout';
  end if;
  -- The base RPC handles idempotency, item/price validation, stock, and lines.
  v_number := public.checkout_order(p_client_order_id, p_payment_method,
    p_items, p_order_type, p_discount_amount);
  select * into v_order from public.orders where client_order_id = p_client_order_id;
  if not found or v_order.order_number <> v_number then
    raise exception 'Saved order could not be confirmed';
  end if;
  if p_cash_received_cents < round(v_order.total_amount * 100)::bigint then
    raise exception 'Cash received is less than the bill total';
  end if;
  if v_order.cash_received_cents is not null
     and v_order.cash_received_cents <> p_cash_received_cents then
    raise exception 'This sale was already saved with a different cash tender';
  end if;
  update public.orders set cash_received_cents = p_cash_received_cents
    where id = v_order.id and cash_received_cents is null;
  return v_number;
end $$;

create or replace function public.correct_issued_order_with_cash(
  p_order_id uuid, p_items jsonb, p_payment_method text,
  p_order_type text, p_discount_amount numeric, p_cash_received_cents bigint
) returns integer language plpgsql security invoker set search_path = public as $$
declare
  v_number integer;
  v_total numeric;
  v_count integer;
begin
  if p_payment_method = 'cash' and
     (p_cash_received_cents is null or p_cash_received_cents < 0) then
    raise exception 'A valid cash tender is required for a cash bill';
  end if;
  if p_payment_method <> 'cash' and p_cash_received_cents is not null then
    raise exception 'Cash tender is only valid for cash payment';
  end if;
  -- The original RPC preserves its correction audit, line and stock handling.
  v_number := public.correct_issued_order(p_order_id, p_items,
    p_payment_method, p_order_type, p_discount_amount);
  select total_amount into v_total from public.orders where id = p_order_id;
  if not found then raise exception 'Corrected order could not be confirmed'; end if;
  if p_payment_method = 'cash' and
     p_cash_received_cents < round(v_total * 100)::bigint then
    raise exception 'Cash received is less than the corrected bill total';
  end if;
  update public.orders set cash_received_cents = p_cash_received_cents
    where id = p_order_id;
  get diagnostics v_count = row_count;
  if v_count <> 1 then raise exception 'Cash tender update denied'; end if;
  return v_number;
end $$;

create or replace function public.get_order_receipt(
  p_order_id uuid default null, p_order_number integer default null
) returns jsonb language plpgsql security invoker set search_path = public as $$
declare v_order public.orders%rowtype; v_lines jsonb;
begin
  if (p_order_id is null) = (p_order_number is null) then
    raise exception 'Supply either order ID or order number';
  end if;
  begin
    select * into strict v_order from public.orders where status = 'completed'
      and ((p_order_id is not null and id = p_order_id)
        or (p_order_number is not null and order_number = p_order_number));
  exception when no_data_found then raise exception 'Order not found or access denied';
    when too_many_rows then raise exception 'Ambiguous order number; open the receipt using its order ID';
  end;
  select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'item_id', l.item_id,
    'name', coalesce(l.item_name, i.name, '[Item unavailable]'),
    'name_is_snapshot', l.item_name is not null, 'quantity', l.quantity,
    'unit_price_cents', round(l.unit_price*100)::bigint,
    'subtotal_cents', round(l.subtotal*100)::bigint,
    'modifiers', coalesce(l.modifiers, '[]'::jsonb))
    order by l.line_position nulls last,l.id),'[]'::jsonb) into v_lines
  from public.order_items l left join public.items i on i.id = l.item_id
  where l.order_id = v_order.id;
  return jsonb_build_object('id', v_order.id, 'order_number', v_order.order_number,
    'created_at', v_order.created_at, 'order_type', v_order.order_type,
    'payment_method', v_order.payment_method,
    'total_cents', round(v_order.total_amount*100)::bigint,
    'discount_cents', round(v_order.discount_amount*100)::bigint,
    'cash_received_cents', v_order.cash_received_cents, 'lines', v_lines);
end $$;

revoke all on function public.checkout_order_with_cash(uuid,text,jsonb,text,numeric,bigint) from public;
grant execute on function public.checkout_order_with_cash(uuid,text,jsonb,text,numeric,bigint)
  to anon, authenticated;
revoke all on function public.correct_issued_order_with_cash(uuid,jsonb,text,text,numeric,bigint)
  from public, anon;
grant execute on function public.correct_issued_order_with_cash(uuid,jsonb,text,text,numeric,bigint)
  to authenticated;
grant execute on function public.get_order_receipt(uuid,integer) to anon, authenticated;
notify pgrst, 'reload schema';
commit;
