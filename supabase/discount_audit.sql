-- Apply after checkout_order.sql, unpaid_bills.sql, and order/receipt migrations.
-- Discount reasons are saved with unpaid bills and each applied paid discount
-- receives an idempotent audit event linked to its completed order.
begin;

alter table public.unpaid_bills
  add column if not exists discount_reason text not null default '',
  add column if not exists discount_event_id uuid;

create table if not exists public.audit_logs (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null unique,
  event_type text not null check (event_type = 'discount_applied'),
  order_id uuid not null references public.orders(id) on delete restrict,
  actor_id uuid default auth.uid(),
  actor_role text not null check (actor_role in ('admin', 'cashier')),
  actor_label text not null default 'Local POS',
  event_at timestamptz not null default now(),
  amount_cents bigint not null check (amount_cents > 0),
  reason text not null check (length(trim(reason)) between 1 and 160),
  details jsonb not null default '{}'::jsonb
);

create index if not exists audit_logs_discount_created_idx
  on public.audit_logs(event_at desc, id desc);
alter table public.audit_logs enable row level security;
drop policy if exists audit_logs_read_staff on public.audit_logs;
create policy audit_logs_read_staff on public.audit_logs
  for select to authenticated using (true);
grant select on public.audit_logs to authenticated;

drop function if exists public.log_order_discount(integer,bigint,text,uuid,text);

create or replace function public.log_order_discount(
  p_order_number integer,
  p_discount_cents bigint,
  p_reason text,
  p_event_id uuid,
  p_actor_role text,
  p_actor_label text default 'Local POS'
) returns uuid
language plpgsql security definer set search_path = public, auth, pg_temp as $$
declare
  v_order public.orders%rowtype;
  v_log_id uuid;
begin
  if p_order_number is null or p_discount_cents is null or p_discount_cents <= 0
     or p_event_id is null
     or length(trim(coalesce(p_reason, ''))) not between 1 and 160
     or length(trim(coalesce(p_actor_label, ''))) not between 1 and 160
     or p_actor_role not in ('admin', 'cashier') then
    raise exception 'A valid discounted order, role, and reason are required';
  end if;

  select * into v_order from public.orders
    where order_number = p_order_number and status = 'completed';
  if not found or round(v_order.discount_amount * 100)::bigint <> p_discount_cents then
    raise exception 'The saved order discount does not match the audit request';
  end if;

  insert into public.audit_logs(
    event_id, event_type, order_id, actor_id, actor_role, actor_label,
    amount_cents, reason, details
  ) values (
    p_event_id, 'discount_applied', v_order.id, auth.uid(), p_actor_role,
    trim(p_actor_label),
    p_discount_cents, trim(p_reason),
    jsonb_build_object('order_number', v_order.order_number,
      'total_amount', v_order.total_amount,
      'discount_amount', v_order.discount_amount,
      'payment_method', v_order.payment_method,
      'order_type', v_order.order_type)
  ) on conflict (event_id) do nothing
  returning id into v_log_id;

  if v_log_id is null then
    select id into v_log_id from public.audit_logs where event_id = p_event_id;
  end if;
  return v_log_id;
end;
$$;

revoke all on function public.log_order_discount(integer,bigint,text,uuid,text,text)
  from public;
grant execute on function public.log_order_discount(integer,bigint,text,uuid,text,text)
  to anon, authenticated;

notify pgrst, 'reload schema';
commit;
