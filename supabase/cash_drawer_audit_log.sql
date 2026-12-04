-- Apply after cashier_shifts.sql, cash_drawer_finance_link.sql,
-- suppliers.sql and unpaid_bills_audit.sql.
-- Adds cash-handling activity to the shared Admin Audit Log.
begin;

alter table public.supplier_payments
  add column if not exists created_by uuid null;

create or replace function public.record_supplier_payment(
  p_purchase_id uuid, p_amount_cents bigint, p_payment_method text,
  p_payment_date date, p_note text
) returns uuid language plpgsql security invoker set search_path = public as $$
declare
  v_total numeric(12,2); v_paid numeric(12,2); v_payment uuid;
  v_supplier_name text; v_invoice text;
begin
  if p_purchase_id is null or p_amount_cents is null or p_amount_cents <= 0
    or p_amount_cents > 999999999999 or p_payment_date is null
    or p_payment_method not in ('cash','cash_drawer','bank_transfer','card')
    or length(coalesce(p_note,'')) > 300 then
    raise exception 'Enter a valid supplier payment';
  end if;
  select p.total_amount, s.name, p.supplier_invoice
    into v_total, v_supplier_name, v_invoice
    from public.supplier_purchases p join public.suppliers s on s.id = p.supplier_id
    where p.id = p_purchase_id for update of p;
  if not found then raise exception 'Purchase not found or payment access denied'; end if;
  select coalesce(sum(amount),0) into v_paid from public.supplier_payments
    where purchase_id = p_purchase_id;
  if p_amount_cents::numeric / 100 > v_total - v_paid then
    raise exception 'Payment exceeds the outstanding supplier balance';
  end if;
  insert into public.supplier_payments
    (purchase_id, amount, payment_method, payment_date, note, created_by)
    values (p_purchase_id, p_amount_cents::numeric / 100, p_payment_method,
      p_payment_date, btrim(coalesce(p_note,'')), auth.uid()) returning id into v_payment;
  insert into public.finance_entries
    (entry_date, entry_type, amount, category, note, supplier_payment_id)
    values (p_payment_date, 'expense', p_amount_cents::numeric / 100,
      'Supplier payment', concat_ws(' · ', 'Supplier: ' || v_supplier_name,
        nullif('Invoice ' || nullif(v_invoice, ''), 'Invoice '),
        nullif(btrim(coalesce(p_note,'')), '')), v_payment);
  return v_payment;
end $$;

create or replace function public.get_business_audit_log(
  p_search text default '', p_limit integer default 100
) returns table(
  id uuid, event_type text, event_at timestamptz, title text,
  details jsonb, actor_id uuid
) language sql stable security invoker set search_path=public as $$
  with events as (
    select v.id, 'bill_voided'::text as event_type, v.voided_at as event_at,
      'Bill #' || coalesce(v.receipt_snapshot->>'order_number','?') || ' voided' as title,
      jsonb_build_object('reason',v.reason,'total_cents',v.receipt_snapshot->'total_cents','tracked_stock_restocked',v.tracked_stock_restocked,'restocked_stock',v.restocked_stock,'receipt',v.receipt_snapshot) as details, v.voided_by as actor_id from public.order_voids v
    union all select p.id, 'price_changed', p.changed_at, p.item_name || ' price changed', jsonb_build_object('old_price',p.old_price,'new_price',p.new_price),p.changed_by from public.item_price_changes p
    union all select s.id, 'stock_adjusted', s.created_at, s.item_name || case when s.reason = 'supplier_purchase' then ' stock received' else ' stock adjusted' end, jsonb_build_object('reason',s.reason,'note',s.note,'quantity',s.quantity,'stock_before',s.stock_before,'stock_after',s.stock_after),s.adjusted_by from public.stock_adjustments s
    union all select c.id, 'bill_corrected', c.corrected_at, 'Bill #' || coalesce(c.previous_receipt->>'order_number','?') || ' corrected', jsonb_build_object('previous_receipt',c.previous_receipt),c.corrected_by from public.order_corrections c
    union all select e.id, 'unpaid_bill_corrected', e.changed_at, 'Unpaid bill #' || e.order_number || ' corrected', jsonb_build_object('source','unpaid_bills','old_total',e.previous_state->'total_amount','new_total',e.updated_state->'total_amount','previous_state',e.previous_state,'updated_state',e.updated_state),e.changed_by from public.unpaid_bill_edits e
    union all select s.id, 'cash_shift_opened', s.opened_at, 'Cash shift opened', jsonb_build_object('opening_cash_cents',s.opening_cash_cents),s.opened_by from public.cashier_shifts s
    union all select s.id, 'cash_shift_closed', s.closed_at, 'Cash shift closed', jsonb_build_object('expected_cash_cents',s.expected_cash_cents,'actual_cash_cents',s.actual_cash_cents,'variance_cents',s.variance_cents),s.closed_by from public.cashier_shifts s where s.closed_at is not null
    union all select m.id, 'cash_drawer_movement', m.created_at, case when m.movement_type='paid_in' then 'Cash paid in' else 'Cash paid out' end, jsonb_build_object('movement_type',m.movement_type,'amount_cents',m.amount_cents,'reason',m.reason,'finance_entry_id',m.finance_entry_id),m.created_by from public.cash_drawer_movements m
    union all select pay.id, 'supplier_payment', pay.created_at, case when pay.payment_method='cash_drawer' then 'Supplier paid from cash drawer' else 'Supplier payment recorded' end, jsonb_build_object('supplier_name',sup.name,'purchase_number',purchase.purchase_number,'payment_method',pay.payment_method,'amount_cents',round(pay.amount*100)::bigint,'payment_date',pay.payment_date,'note',pay.note),pay.created_by from public.supplier_payments pay join public.supplier_purchases purchase on purchase.id=pay.purchase_id join public.suppliers sup on sup.id=purchase.supplier_id
  )
  select e.id,e.event_type,e.event_at,e.title,e.details,e.actor_id from events e
  where coalesce(trim(p_search),'')='' or e.title ilike '%'||trim(p_search)||'%'
    or e.event_type ilike '%'||trim(p_search)||'%'
    or coalesce(e.details->>'reason','') ilike '%'||trim(p_search)||'%'
    or coalesce(e.details->>'note','') ilike '%'||trim(p_search)||'%'
    or coalesce(e.details->>'supplier_name','') ilike '%'||trim(p_search)||'%'
  order by e.event_at desc,e.id desc
  limit greatest(1,least(coalesce(p_limit,100),500));
$$;

grant execute on function public.get_business_audit_log(text,integer) to anon, authenticated;
notify pgrst, 'reload schema';
commit;
