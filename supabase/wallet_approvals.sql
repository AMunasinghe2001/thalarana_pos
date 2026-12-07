-- Wallet ledger and approval queue. Apply after backend_role_security.sql,
-- business_accounts.sql, cashier_shifts.sql, checkout/split payment scripts,
-- and supplier/asset finance-link scripts.
begin;

create table if not exists public.wallet_entries (
  id uuid primary key default gen_random_uuid(),
  source_key text unique,
  entry_type text not null check (entry_type in ('inflow', 'expense')),
  source_type text not null check (source_type in ('owner_top_up', 'card_payment', 'bank_transfer', 'cash_summary', 'expense')),
  amount_cents bigint not null check (amount_cents > 0),
  event_date date not null,
  title text not null check (length(btrim(title)) between 1 and 160),
  reference text not null default '' check (length(reference) <= 160),
  note text not null default '' check (length(note) <= 500),
  status text not null default 'pending' check (status in ('pending', 'accepted', 'rejected')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id),
  check ((status = 'pending' and reviewed_at is null and reviewed_by is null)
      or (status <> 'pending' and reviewed_at is not null and reviewed_by is not null))
);
create index if not exists wallet_entries_status_created_idx
  on public.wallet_entries(status, created_at desc);
create index if not exists wallet_entries_event_date_idx
  on public.wallet_entries(event_date desc, created_at desc);
alter table public.wallet_entries enable row level security;
revoke all on public.wallet_entries from public, anon, authenticated;
grant select on public.wallet_entries to authenticated;
drop policy if exists wallet_entries_admin_read on public.wallet_entries;
create policy wallet_entries_admin_read on public.wallet_entries for select to authenticated
  using (private.is_admin_session());
drop policy if exists wallet_entries_admin_insert on public.wallet_entries;
drop policy if exists wallet_entries_admin_update on public.wallet_entries;

create or replace function public.wallet_balance_cents()
returns bigint language sql stable security invoker set search_path = pg_catalog, public, private, pg_temp as $$
  select coalesce(sum(case when entry_type = 'inflow' then amount_cents else -amount_cents end), 0)::bigint
  from public.wallet_entries where status = 'accepted'
$$;

create or replace function public.add_wallet_owner_top_up(
  p_amount_cents bigint, p_source text default 'owner capital',
  p_date date default ((now() at time zone 'Asia/Colombo')::date), p_note text default ''
) returns uuid language plpgsql security definer set search_path = pg_catalog, public, private, auth, pg_temp as $$
declare v_id uuid;
begin
  if auth.uid() is null or not private.is_admin_session() then raise exception 'Verified Admin session required'; end if;
  if p_amount_cents is null or p_amount_cents <= 0 or p_amount_cents > 999999999999
     or p_date is null or p_date > (now() at time zone 'Asia/Colombo')::date
     or length(btrim(coalesce(p_source,''))) not between 1 and 80
     or length(coalesce(p_note,'')) > 500 then raise exception 'Enter valid top-up details'; end if;
  insert into public.wallet_entries(entry_type, source_type, amount_cents, event_date, title, reference, note)
  values ('inflow', 'owner_top_up', p_amount_cents, p_date, 'Owner top-up', btrim(p_source), btrim(coalesce(p_note,'')))
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.prepare_wallet_cash_summary(p_date date)
returns uuid language plpgsql security definer set search_path = pg_catalog, public, private, auth, pg_temp as $$
declare v_amount bigint; v_id uuid; v_key text;
begin
  if auth.uid() is null or not private.is_admin_session() then raise exception 'Verified Admin session required'; end if;
  if p_date is null or p_date > (now() at time zone 'Asia/Colombo')::date then raise exception 'Choose a valid business date'; end if;
  -- Cash is aggregated from completed cash orders plus cash lines on split
  -- orders. Card/transfer lines and already-reviewed wallet entries are excluded.
  select coalesce(sum(x.amount_cents), 0)::bigint into v_amount from (
    select round(o.total_amount * 100)::bigint as amount_cents
    from public.orders o
    where o.status = 'completed' and o.payment_method = 'cash'
      and (o.created_at at time zone 'Asia/Colombo')::date = p_date
      and not exists (select 1 from public.order_payments op where op.order_id = o.id)
    union all
    select op.amount_cents
    from public.order_payments op join public.orders o on o.id = op.order_id
    where o.status = 'completed' and op.payment_method = 'cash'
      and (o.created_at at time zone 'Asia/Colombo')::date = p_date
  ) x;
  if v_amount <= 0 then raise exception 'No cash sales found for this date'; end if;
  v_key := 'cash-summary:' || p_date::text;
  insert into public.wallet_entries(source_key, entry_type, source_type, amount_cents, event_date, title, reference)
  values (v_key, 'inflow', 'cash_summary', v_amount, p_date, 'Daily cash income', 'Daily close · ' || p_date::text)
  on conflict (source_key) do update set
    amount_cents = excluded.amount_cents, updated_at = now()
  where wallet_entries.status = 'pending'
  returning id into v_id;
  if v_id is null then
    select id into v_id from public.wallet_entries where source_key = v_key;
  end if;
  return v_id;
end $$;

create or replace function public.review_wallet_entry(p_id uuid, p_accept boolean)
returns void language plpgsql security definer set search_path = pg_catalog, public, private, auth, pg_temp as $$
declare v_entry public.wallet_entries%rowtype; v_balance bigint;
begin
  if auth.uid() is null or not private.is_admin_session() then raise exception 'Verified Admin session required'; end if;
  if p_id is null or p_accept is null then raise exception 'Invalid wallet review'; end if;
  -- Serialize balance checks so concurrent expense approvals cannot spend the
  -- same accepted funds twice.
  perform pg_advisory_xact_lock(hashtextextended('thalarana_wallet_ledger', 0));
  select * into v_entry from public.wallet_entries where id = p_id for update;
  if not found then raise exception 'Wallet entry not found or access denied'; end if;
  if v_entry.status <> 'pending' then raise exception 'Wallet entry was already reviewed'; end if;
  if p_accept and v_entry.entry_type = 'expense' then
    select coalesce(sum(case when entry_type = 'inflow' then amount_cents else -amount_cents end), 0)::bigint
      into v_balance from public.wallet_entries where status = 'accepted';
    if v_balance < v_entry.amount_cents then raise exception 'Wallet balance is not sufficient for this expense'; end if;
  end if;
  update public.wallet_entries set status = case when p_accept then 'accepted' else 'rejected' end,
    reviewed_at = now(), reviewed_by = auth.uid() where id = p_id and status = 'pending';
end $$;

create or replace function public.wallet_capture_finance_expense()
returns trigger language plpgsql security definer set search_path = pg_catalog, public, private, auth, pg_temp as $$
begin
  if new.entry_type = 'expense' and new.voided_at is null then
    insert into public.wallet_entries(source_key, entry_type, source_type, amount_cents,
      event_date, title, reference, note)
    values ('expense:' || new.id::text, 'expense', 'expense', round(new.amount * 100)::bigint,
      new.entry_date, new.category, 'Finance entry', new.note)
    on conflict (source_key) do nothing;
  end if;
  return new;
end $$;
drop trigger if exists wallet_capture_finance_expense on public.finance_entries;
create trigger wallet_capture_finance_expense after insert on public.finance_entries
  for each row execute function public.wallet_capture_finance_expense();

create or replace function public.wallet_capture_order()
returns trigger language plpgsql security definer set search_path = pg_catalog, public, private, auth, pg_temp as $$
begin
  if new.status = 'completed' and new.payment_method in ('card', 'transfer')
     and new.total_amount > 0 then
    insert into public.wallet_entries(source_key, entry_type, source_type, amount_cents,
      event_date, title, reference)
    values ('order:' || new.id::text, 'inflow',
      case when new.payment_method = 'card' then 'card_payment' else 'bank_transfer' end,
      round(new.total_amount * 100)::bigint,
      (new.created_at at time zone 'Asia/Colombo')::date,
      case when new.payment_method = 'card' then 'Card payment' else 'Bank transfer' end,
      'Order #' || new.order_number::text)
    on conflict (source_key) do update set amount_cents = excluded.amount_cents,
      source_type = excluded.source_type, title = excluded.title, updated_at = now()
    where wallet_entries.status = 'pending';
  elsif tg_op = 'UPDATE' and old.payment_method in ('card', 'transfer')
      and old.status = 'completed' and (new.status <> 'completed' or new.payment_method = 'split') then
    delete from public.wallet_entries
    where source_key = 'order:' || new.id::text and status = 'pending';
  end if;
  return new;
end $$;
drop trigger if exists wallet_capture_order on public.orders;
create trigger wallet_capture_order after insert or update of total_amount, payment_method, status
  on public.orders for each row execute function public.wallet_capture_order();

-- Split card/transfer tenders are queued by payment line, never by the order
-- header. Cash split lines are counted only in the daily cash summary.
create or replace function public.wallet_capture_order_payment()
returns trigger language plpgsql security definer set search_path = pg_catalog, public, private, auth, pg_temp as $$
declare v_order public.orders%rowtype;
begin
  if new.payment_method not in ('card', 'transfer') then return new; end if;
  select * into v_order from public.orders where id = new.order_id;
  if not found or v_order.status <> 'completed' then return new; end if;
  insert into public.wallet_entries(source_key, entry_type, source_type, amount_cents,
    event_date, title, reference, note)
  values ('order-payment:' || new.id::text, 'inflow',
    case when new.payment_method = 'card' then 'card_payment' else 'bank_transfer' end,
    new.amount_cents, (v_order.created_at at time zone 'Asia/Colombo')::date,
    case when new.payment_method = 'card' then 'Card payment' else 'Bank transfer' end,
    coalesce(nullif(new.reference,''), 'Order #' || v_order.order_number::text),
    'Order #' || v_order.order_number::text)
  on conflict (source_key) do nothing;
  return new;
end $$;
drop trigger if exists wallet_capture_order_payment on public.order_payments;
create trigger wallet_capture_order_payment after insert on public.order_payments
  for each row execute function public.wallet_capture_order_payment();

-- Queue existing settled card/transfer sales too when this migration is first
-- installed. Stable source keys make reruns safe and keep split lines separate.
insert into public.wallet_entries(source_key, entry_type, source_type, amount_cents,
  event_date, title, reference)
select 'order:' || o.id::text, 'inflow',
  case when o.payment_method = 'card' then 'card_payment' else 'bank_transfer' end,
  round(o.total_amount * 100)::bigint,
  (o.created_at at time zone 'Asia/Colombo')::date,
  case when o.payment_method = 'card' then 'Card payment' else 'Bank transfer' end,
  'Order #' || o.order_number::text
from public.orders o
where o.status = 'completed' and o.payment_method in ('card', 'transfer')
  and o.total_amount > 0
  and not exists (select 1 from public.order_payments op where op.order_id = o.id)
on conflict (source_key) do nothing;

insert into public.wallet_entries(source_key, entry_type, source_type, amount_cents,
  event_date, title, reference, note)
select 'order-payment:' || op.id::text, 'inflow',
  case when op.payment_method = 'card' then 'card_payment' else 'bank_transfer' end,
  op.amount_cents, (o.created_at at time zone 'Asia/Colombo')::date,
  case when op.payment_method = 'card' then 'Card payment' else 'Bank transfer' end,
  coalesce(nullif(op.reference,''), 'Order #' || o.order_number::text),
  'Order #' || o.order_number::text
from public.order_payments op join public.orders o on o.id = op.order_id
where o.status = 'completed' and op.payment_method in ('card', 'transfer')
on conflict (source_key) do nothing;

-- Existing cash receipts are backfilled as one pending summary per business
-- date, with split cash lines included and card/transfer lines excluded.
with daily_cash as (
  select (o.created_at at time zone 'Asia/Colombo')::date as business_date,
    round(o.total_amount * 100)::bigint as amount_cents
  from public.orders o
  where o.status = 'completed' and o.payment_method = 'cash'
    and not exists (select 1 from public.order_payments op where op.order_id = o.id)
  union all
  select (o.created_at at time zone 'Asia/Colombo')::date,
    op.amount_cents
  from public.order_payments op join public.orders o on o.id = op.order_id
  where o.status = 'completed' and op.payment_method = 'cash'
), cash_totals as (
  select business_date, sum(amount_cents)::bigint as amount_cents
  from daily_cash group by business_date having sum(amount_cents) > 0
)
insert into public.wallet_entries(source_key, entry_type, source_type, amount_cents,
  event_date, title, reference)
select 'cash-summary:' || business_date::text, 'inflow', 'cash_summary', amount_cents,
  business_date, 'Daily cash income', 'Daily close · ' || business_date::text
from cash_totals
on conflict (source_key) do nothing;

revoke all on function public.wallet_balance_cents() from public, anon;
revoke all on function public.add_wallet_owner_top_up(bigint,text,date,text) from public, anon;
revoke all on function public.prepare_wallet_cash_summary(date) from public, anon;
revoke all on function public.review_wallet_entry(uuid,boolean) from public, anon;
grant execute on function public.wallet_balance_cents() to authenticated;
grant execute on function public.add_wallet_owner_top_up(bigint,text,date,text) to authenticated;
grant execute on function public.prepare_wallet_cash_summary(date) to authenticated;
grant execute on function public.review_wallet_entry(uuid,boolean) to authenticated;
notify pgrst, 'reload schema';
commit;

