-- Apply after unpaid_bills_edit.sql and void_orders_audit.sql.
-- Every unpaid order content change and its audit row commit together.
begin;

create table if not exists public.unpaid_bill_edits (
  id uuid primary key default gen_random_uuid(),
  bill_id uuid not null,
  order_number integer not null,
  changed_at timestamptz not null default now(),
  changed_by uuid default auth.uid(),
  previous_state jsonb not null,
  updated_state jsonb not null
);
create index if not exists unpaid_bill_edits_changed_at_idx
  on public.unpaid_bill_edits(changed_at desc);
alter table public.unpaid_bill_edits enable row level security;
grant select on public.unpaid_bill_edits to anon, authenticated;
drop policy if exists unpaid_bill_edits_read on public.unpaid_bill_edits;
create policy unpaid_bill_edits_read on public.unpaid_bill_edits
  for select to anon, authenticated using (true);

create or replace function public.audit_unpaid_bill_edit()
returns trigger language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if row(old.order_type, old.items, old.display_items, old.discount_amount, old.total_amount)
     is distinct from
     row(new.order_type, new.items, new.display_items, new.discount_amount, new.total_amount) then
    insert into public.unpaid_bill_edits(
      bill_id, order_number, changed_by, previous_state, updated_state
    ) values (
      old.id, old.order_number, auth.uid(),
      jsonb_build_object('order_type', old.order_type, 'items', old.items,
        'display_items', old.display_items, 'discount_amount', old.discount_amount,
        'total_amount', old.total_amount, 'revision', old.revision),
      jsonb_build_object('order_type', new.order_type, 'items', new.items,
        'display_items', new.display_items, 'discount_amount', new.discount_amount,
        'total_amount', new.total_amount, 'revision', new.revision)
    );
  end if;
  return new;
end $$;
drop trigger if exists audit_unpaid_bill_edit on public.unpaid_bills;
create trigger audit_unpaid_bill_edit
  after update of order_type, items, display_items, discount_amount, total_amount
  on public.unpaid_bills for each row execute function public.audit_unpaid_bill_edit();
revoke all on function public.audit_unpaid_bill_edit() from public, anon, authenticated;

create or replace function public.get_business_audit_log(
  p_search text default '', p_limit integer default 100
) returns table(
  id uuid, event_type text, event_at timestamptz, title text,
  details jsonb, actor_id uuid
) language sql stable security invoker set search_path=public as $$
  with events as (
    select v.id, 'bill_voided'::text as event_type, v.voided_at as event_at,
      'Bill #' || coalesce(v.receipt_snapshot->>'order_number','?') || ' voided' as title,
      jsonb_build_object('reason',v.reason,'total_cents',v.receipt_snapshot->'total_cents',
        'tracked_stock_restocked',v.tracked_stock_restocked,
        'restocked_stock',v.restocked_stock,
        'receipt',v.receipt_snapshot) as details, v.voided_by as actor_id
      from public.order_voids v
    union all
    select p.id, 'price_changed', p.changed_at,
      p.item_name || ' price changed',
      jsonb_build_object('old_price',p.old_price,'new_price',p.new_price),p.changed_by
      from public.item_price_changes p
    union all
    select s.id, 'stock_adjusted', s.created_at,
      s.item_name || case when s.reason = 'supplier_purchase'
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
        'old_total', e.previous_state->'total_amount',
        'new_total', e.updated_state->'total_amount',
        'previous_state', e.previous_state,
        'updated_state', e.updated_state), e.changed_by
      from public.unpaid_bill_edits e
  )
  select e.id,e.event_type,e.event_at,e.title,e.details,e.actor_id
  from events e
  where coalesce(trim(p_search),'')='' or e.title ilike '%'||trim(p_search)||'%'
    or e.event_type ilike '%'||trim(p_search)||'%'
    or coalesce(e.details->>'reason','') ilike '%'||trim(p_search)||'%'
    or coalesce(e.details->>'note','') ilike '%'||trim(p_search)||'%'
  order by e.event_at desc,e.id desc
  limit greatest(1,least(coalesce(p_limit,100),500));
$$;
grant execute on function public.get_business_audit_log(text,integer) to anon, authenticated;
notify pgrst, 'reload schema';
commit;
