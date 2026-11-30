-- Apply after offline_order_sync.sql, cash_tender.sql and order_history.sql.
-- One completed order can be settled by several payment lines.
begin;

create table if not exists public.order_payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  payment_method text not null check (payment_method in ('cash','card','transfer','lanka_qr')),
  amount_cents bigint not null check (amount_cents > 0),
  cash_received_cents bigint null check (cash_received_cents is null or cash_received_cents >= amount_cents),
  reference text not null default '' check (length(reference) <= 100),
  created_at timestamptz not null default now()
);
create index if not exists order_payments_order_idx on public.order_payments(order_id);
alter table public.orders drop constraint if exists orders_payment_method_check;
alter table public.orders add constraint orders_payment_method_check check (payment_method in ('cash','card','transfer','lanka_qr','split'));
alter table public.order_payments enable row level security;
grant select, insert on public.order_payments to anon, authenticated;
drop policy if exists order_payments_read on public.order_payments;
create policy order_payments_read on public.order_payments for select to anon, authenticated using (true);
drop policy if exists order_payments_insert on public.order_payments;
create policy order_payments_insert on public.order_payments for insert to anon, authenticated with check (true);

create or replace function public.checkout_order_with_split_payments(
  p_client_order_id uuid, p_items jsonb, p_order_type text, p_discount_amount numeric,
  p_payments jsonb
) returns integer language plpgsql security invoker set search_path=public as $$
declare v_number integer; v_order public.orders%rowtype; v_payment jsonb;
  v_total_cents bigint; v_paid bigint := 0; v_cash_received bigint := 0; v_count integer := 0;
begin
  if p_payments is null or jsonb_typeof(p_payments) <> 'array' or jsonb_array_length(p_payments) not between 2 and 4 then
    raise exception 'Enter 2 to 4 split payment lines'; end if;
  for v_payment in select value from jsonb_array_elements(p_payments) loop
    if coalesce(v_payment->>'payment_method','') not in ('cash','card','transfer','lanka_qr')
       or coalesce((v_payment->>'amount_cents')::bigint,0) <= 0 then raise exception 'Invalid split payment line'; end if;
    if v_payment->>'payment_method' = 'cash' then
      if coalesce((v_payment->>'cash_received_cents')::bigint,0) < (v_payment->>'amount_cents')::bigint then raise exception 'Cash received is less than cash payment'; end if;
      v_cash_received := v_cash_received + (v_payment->>'cash_received_cents')::bigint;
    end if;
    v_paid := v_paid + (v_payment->>'amount_cents')::bigint; v_count := v_count + 1;
  end loop;
  v_number := public.checkout_order(p_client_order_id,'card',p_items,p_order_type,p_discount_amount);
  select * into v_order from public.orders where client_order_id=p_client_order_id;
  v_total_cents := round(v_order.total_amount*100)::bigint;
  if v_paid <> v_total_cents then raise exception 'Split payments must equal bill total'; end if;
  if exists(select 1 from public.order_payments where order_id=v_order.id) then return v_number; end if;
  insert into public.order_payments(order_id,payment_method,amount_cents,cash_received_cents,reference)
  select v_order.id, value->>'payment_method',(value->>'amount_cents')::bigint,
    case when value->>'payment_method'='cash' then (value->>'cash_received_cents')::bigint else null end,
    coalesce(value->>'reference','') from jsonb_array_elements(p_payments);
  update public.orders set payment_method='split',cash_received_cents=nullif(v_cash_received,0) where id=v_order.id;
  return v_number;
end $$;
grant execute on function public.checkout_order_with_split_payments(uuid,jsonb,text,numeric,jsonb) to anon,authenticated;
notify pgrst,'reload schema';
commit;
