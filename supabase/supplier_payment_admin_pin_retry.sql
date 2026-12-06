-- Make the supplier payment RPC report an expired Admin PIN session as an
-- authorization error. The client can then prompt for the PIN and retry,
-- instead of the RLS-filtered purchase lookup appearing to be missing.
begin;

do $$ begin
  if to_regprocedure('private.is_admin_session()') is null then
    raise exception 'Apply backend_role_security.sql before supplier_payment_admin_pin_retry.sql';
  end if;
end $$;

create or replace function public.record_supplier_payment(
  p_purchase_id uuid,
  p_amount_cents bigint,
  p_payment_method text,
  p_payment_date date,
  p_note text
) returns uuid language plpgsql security invoker set search_path = public as $$
declare
  v_total numeric(12,2);
  v_paid numeric(12,2);
  v_returned numeric(12,2);
  v_applied_credit numeric(12,2);
  v_payment uuid;
  v_supplier_name text;
  v_invoice text;
begin
  -- The current development login bypass may use anon. Authenticated users
  -- must have a verified Admin session when the Admin PIN policy requires it.
  if auth.uid() is not null and not private.is_admin_session() then
    raise exception using errcode = '42501',
      message = 'Verified Admin session required';
  end if;
  if p_purchase_id is null or p_amount_cents is null or p_amount_cents <= 0
    or p_amount_cents > 999999999999 or p_payment_date is null
    or p_payment_method not in ('cash','cash_drawer','bank_transfer','card')
    or length(coalesce(p_note,'')) > 300 then
    raise exception 'Enter a valid supplier payment';
  end if;
  select p.total_amount, s.name, p.supplier_invoice
    into v_total, v_supplier_name, v_invoice
    from public.supplier_purchases p
    join public.suppliers s on s.id = p.supplier_id
    where p.id = p_purchase_id for update of p;
  if not found then
    raise exception 'Purchase not found or payment access denied';
  end if;
  select coalesce(sum(amount),0) into v_paid from public.supplier_payments
    where purchase_id = p_purchase_id;
  select coalesce(sum(total_amount),0) into v_returned from public.supplier_returns
    where purchase_id = p_purchase_id;
  select coalesce(sum(amount),0) into v_applied_credit
    from public.supplier_return_credit_applications
    where purchase_id = p_purchase_id;
  if p_amount_cents::numeric / 100 >
      v_total - v_paid - v_returned - v_applied_credit then
    raise exception 'Payment exceeds the outstanding supplier balance';
  end if;
  insert into public.supplier_payments
    (purchase_id, amount, payment_method, payment_date, note)
    values (p_purchase_id, p_amount_cents::numeric / 100, p_payment_method,
      p_payment_date, btrim(coalesce(p_note,''))) returning id into v_payment;
  insert into public.finance_entries
    (entry_date, entry_type, amount, category, note, supplier_payment_id)
    values (p_payment_date, 'expense', p_amount_cents::numeric / 100,
      'Supplier payment', concat_ws(' · ', 'Supplier: ' || v_supplier_name,
        nullif('Invoice ' || nullif(v_invoice,''), 'Invoice '),
        nullif(btrim(coalesce(p_note,'')),'')), v_payment);
  return v_payment;
end $$;

grant execute on function public.record_supplier_payment(uuid,bigint,text,date,text)
  to authenticated;
notify pgrst, 'reload schema';
commit;
