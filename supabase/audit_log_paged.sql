-- Apply after void_orders_audit.sql, unpaid_bills_audit.sql, and
-- cash_drawer_audit_log.sql. Adds a separate RPC to preserve older clients.
-- Filters before the page limit and uses a stable cursor for older events.
begin;

create or replace function public.get_business_audit_log_page(
  p_start date,
  p_end date,
  p_category text default null,
  p_search text default '',
  p_limit integer default 101,
  p_before_event_at timestamptz default null,
  p_before_event_type text default null,
  p_before_id uuid default null
) returns table(
  id uuid, event_type text, event_at timestamptz, title text,
  details jsonb, actor_id uuid
) language sql stable security invoker set search_path=public as $$
  with events as (
    select v.id, 'bill_voided'::text as event_type, v.voided_at as event_at,
      'Bill #' || coalesce(v.receipt_snapshot->>'order_number','?') || ' voided' as title,
      jsonb_build_object('reason',v.reason,'total_cents',v.receipt_snapshot->'total_cents',
        'tracked_stock_restocked',v.tracked_stock_restocked,
        'restocked_stock',v.restocked_stock,'receipt',v.receipt_snapshot) as details,
      v.voided_by as actor_id from public.order_voids v
    union all
    select p.id, 'price_changed', p.changed_at, p.item_name || ' price changed',
      jsonb_build_object('old_price',p.old_price,'new_price',p.new_price),p.changed_by
      from public.item_price_changes p
    union all
    select s.id, 'stock_adjusted', s.created_at,
      s.item_name || case when s.reason='supplier_purchase'
        then ' stock received' else ' stock adjusted' end,
      jsonb_build_object('reason',s.reason,'note',s.note,'quantity',s.quantity,
        'stock_before',s.stock_before,'stock_after',s.stock_after),s.adjusted_by
      from public.stock_adjustments s
    union all
    select c.id, 'bill_corrected', c.corrected_at,
      'Bill #' || coalesce(c.previous_receipt->>'order_number','?') || ' corrected',
      jsonb_build_object('previous_receipt',c.previous_receipt),c.corrected_by
      from public.order_corrections c
    union all
    select e.id, 'unpaid_bill_corrected', e.changed_at,
      'Unpaid bill #' || e.order_number || ' corrected',
      jsonb_build_object('source','unpaid_bills',
        'old_total',e.previous_state->'total_amount',
        'new_total',e.updated_state->'total_amount',
        'previous_state',e.previous_state,'updated_state',e.updated_state),e.changed_by
      from public.unpaid_bill_edits e
    union all
    select s.id, 'cash_shift_opened', s.opened_at, 'Cash shift opened',
      jsonb_build_object('opening_cash_cents',s.opening_cash_cents),s.opened_by
      from public.cashier_shifts s
    union all
    select s.id, 'cash_shift_closed', s.closed_at, 'Cash shift closed',
      jsonb_build_object('expected_cash_cents',s.expected_cash_cents,
        'actual_cash_cents',s.actual_cash_cents,'variance_cents',s.variance_cents),s.closed_by
      from public.cashier_shifts s where s.closed_at is not null
    union all
    select m.id, 'cash_drawer_movement', m.created_at,
      case when m.movement_type='paid_in' then 'Cash paid in' else 'Cash paid out' end,
      jsonb_build_object('movement_type',m.movement_type,'amount_cents',m.amount_cents,
        'reason',m.reason,'finance_entry_id',m.finance_entry_id),m.created_by
      from public.cash_drawer_movements m
    union all
    select pay.id, 'supplier_payment', pay.created_at,
      case when pay.payment_method='cash' then 'Supplier paid by cash'
        else 'Supplier payment recorded' end,
      jsonb_build_object('supplier_name',sup.name,'purchase_number',purchase.purchase_number,
        'payment_method',pay.payment_method,'amount_cents',round(pay.amount*100)::bigint,
        'payment_date',pay.payment_date,'note',pay.note),pay.created_by
      from public.supplier_payments pay
      join public.supplier_purchases purchase on purchase.id=pay.purchase_id
      join public.suppliers sup on sup.id=purchase.supplier_id
  )
  select e.id,e.event_type,e.event_at,e.title,e.details,e.actor_id
  from events e
  where p_start is not null and p_end is not null and p_end >= p_start
    and e.event_at >= (p_start::timestamp at time zone 'Asia/Colombo')
    and e.event_at < ((p_end + 1)::timestamp at time zone 'Asia/Colombo')
    and (p_category is null or p_category='all'
      or (p_category='stock_adjusted' and e.event_type='stock_adjusted'
        and e.details->>'reason' in ('damaged','expired','lost','other'))
      or (p_category='cash_shift' and e.event_type like 'cash_shift_%')
      or e.event_type=p_category)
    and (coalesce(btrim(p_search),'')=''
      or e.title ilike '%'||btrim(p_search)||'%'
      or e.event_type ilike '%'||btrim(p_search)||'%'
      or coalesce(e.details->>'reason','') ilike '%'||btrim(p_search)||'%'
      or coalesce(e.details->>'note','') ilike '%'||btrim(p_search)||'%'
      or coalesce(e.details->>'supplier_name','') ilike '%'||btrim(p_search)||'%')
    and (p_before_event_at is null
      or (e.event_at,e.event_type,e.id)
         < (p_before_event_at,p_before_event_type,p_before_id))
  order by e.event_at desc,e.event_type desc,e.id desc
  limit greatest(1,least(coalesce(p_limit,101),201));
$$;

grant execute on function public.get_business_audit_log_page(
  date,date,text,text,integer,timestamptz,text,uuid
) to anon, authenticated;
notify pgrst, 'reload schema';
commit;
