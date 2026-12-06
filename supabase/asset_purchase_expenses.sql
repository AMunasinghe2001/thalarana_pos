-- Apply after assets.sql, finance_categories.sql, cash_drawer_payment_method.sql,
-- backend_role_security.sql, and the current Admin PIN policy.
-- Only amounts actually paid are written to finance_entries, exactly once.
begin;

do $$ begin
  if to_regclass('public.assets') is null
     or to_regclass('public.finance_entries') is null
     or to_regclass('public.finance_categories') is null
     or to_regprocedure('public.add_finance_entry(date,text,bigint,text,text,uuid,text)') is null then
    raise exception 'Apply assets.sql, finance_categories.sql, and cash_drawer_payment_method.sql first';
  end if;
end $$;

alter table public.assets
  add column if not exists paid_amount numeric(14,2) not null default 0;
alter table public.assets
  drop constraint if exists assets_paid_amount_check;
alter table public.assets
  add constraint assets_paid_amount_check
  check (paid_amount >= 0 and paid_amount <= purchase_cost);
alter table public.assets
  add column if not exists create_request_id uuid;
create unique index if not exists assets_create_request_id_unique
  on public.assets(create_request_id) where create_request_id is not null;

create table if not exists public.asset_payments (
  id uuid primary key default gen_random_uuid(),
  asset_id uuid not null references public.assets(id) on delete restrict,
  request_id uuid not null unique,
  amount_cents bigint not null check (amount_cents > 0),
  payment_date date not null,
  payment_method text not null check (payment_method in
    ('cash', 'cash_drawer', 'card', 'bank_transfer', 'other')),
  finance_entry_id uuid not null unique references public.finance_entries(id),
  note text not null default '' check (length(note) <= 200),
  created_at timestamptz not null default now()
);
create index if not exists asset_payments_asset_date_idx
  on public.asset_payments(asset_id, payment_date desc, created_at desc);
alter table public.asset_payments enable row level security;
revoke all on public.asset_payments from public, anon, authenticated;
grant select on public.asset_payments to authenticated;
drop policy if exists asset_payments_admin_read on public.asset_payments;
create policy asset_payments_admin_read on public.asset_payments
  for select to authenticated using (private.is_admin());
drop policy if exists asset_payments_admin_read_gate on public.asset_payments;
create policy asset_payments_admin_read_gate on public.asset_payments
  as restrictive for select to authenticated using (private.is_admin());

insert into public.finance_categories(entry_type, name, is_active)
values ('expense', 'Asset purchase', true)
on conflict (entry_type, (lower(name))) do update set is_active = true;

create or replace function public.record_asset_payment(
  p_asset_id uuid,
  p_amount_cents bigint,
  p_payment_date date,
  p_payment_method text,
  p_request_id uuid,
  p_note text default ''
) returns uuid
language plpgsql security definer
set search_path = public, private, auth, pg_temp
as $$
declare
  v_asset public.assets%rowtype;
  v_old public.asset_payments%rowtype;
  v_payment_id uuid;
  v_finance_id uuid;
  v_note text;
begin
  if auth.uid() is null or not private.is_admin_session() then
    raise exception using errcode = '42501', message = 'Verified Admin session required';
  end if;
  if p_asset_id is null or p_amount_cents is null or p_amount_cents <= 0
    or p_amount_cents > 999999999999 or p_payment_date is null
    or p_payment_method not in ('cash','cash_drawer','card','bank_transfer','other')
    or p_request_id is null or length(coalesce(p_note,'')) > 200 then
    raise exception 'Enter valid asset payment details';
  end if;

  select * into v_asset from public.assets where id = p_asset_id for update;
  if not found then raise exception 'Asset not found or access denied'; end if;

  select * into v_old from public.asset_payments where request_id = p_request_id;
  if found then
    if v_old.asset_id <> p_asset_id or v_old.amount_cents <> p_amount_cents
      or v_old.payment_date <> p_payment_date
      or v_old.payment_method <> p_payment_method
      or v_old.note <> btrim(coalesce(p_note,'')) then
      raise exception 'This payment request already exists with different details';
    end if;
    return v_old.id;
  end if;

  if p_amount_cents::numeric > round((v_asset.purchase_cost - v_asset.paid_amount) * 100) then
    raise exception 'Payment exceeds the outstanding asset balance';
  end if;
  if not exists (
    select 1 from public.finance_categories
    where entry_type = 'expense' and is_active and lower(name) = 'asset purchase'
  ) then
    raise exception 'Activate the Asset purchase expense category first';
  end if;

  v_note := left(concat_ws(' · ',
    'Asset purchase: ' || v_asset.name,
    nullif('Tag ' || nullif(v_asset.asset_code,''), 'Tag '),
    nullif(btrim(coalesce(p_note,'')), '')
  ), 300);
  v_finance_id := public.add_finance_entry(
    p_payment_date, 'expense', p_amount_cents, 'Asset purchase',
    v_note, p_request_id, p_payment_method
  );

  update public.assets
    set paid_amount = paid_amount + p_amount_cents::numeric / 100
    where id = p_asset_id;
  insert into public.asset_payments(
    asset_id, request_id, amount_cents, payment_date,
    payment_method, finance_entry_id, note
  ) values (
    p_asset_id, p_request_id, p_amount_cents, p_payment_date,
    p_payment_method, v_finance_id, btrim(coalesce(p_note,''))
  ) returning id into v_payment_id;
  return v_payment_id;
end $$;

create or replace function public.create_asset_with_payment(
  p_request_id uuid,
  p_name text,
  p_category text,
  p_quantity integer,
  p_purchase_cost numeric,
  p_paid_now_cents bigint,
  p_payment_date date,
  p_payment_method text,
  p_purchase_date date,
  p_status text,
  p_asset_code text,
  p_notes text
) returns uuid
language plpgsql security definer
set search_path = public, private, auth, pg_temp
as $$
declare
  v_id uuid;
  v_existing public.assets%rowtype;
begin
  if auth.uid() is null or not private.is_admin_session() then
    raise exception using errcode = '42501', message = 'Verified Admin session required';
  end if;
  if p_request_id is null or length(btrim(coalesce(p_name,''))) not between 1 and 160
    or length(btrim(coalesce(p_category,''))) not between 1 and 80
    or p_quantity is null or p_quantity < 1
    or p_purchase_cost is null or p_purchase_cost < 0
    or p_paid_now_cents is null or p_paid_now_cents < 0
    or p_paid_now_cents::numeric > round(p_purchase_cost * 100)
    or p_status not in ('active','under_repair','damaged','disposed')
    or length(coalesce(p_asset_code,'')) > 60 or length(coalesce(p_notes,'')) > 1000 then
    raise exception 'Enter valid asset details';
  end if;
  if p_paid_now_cents > 0 and (p_payment_date is null
    or p_payment_method not in ('cash','cash_drawer','card','bank_transfer','other')) then
    raise exception 'Choose a payment date and method for the amount paid';
  end if;
  if not exists (select 1 from public.asset_categories
      where name = btrim(p_category) and is_active) then
    raise exception 'Choose an active asset category';
  end if;

  select * into v_existing from public.assets
    where create_request_id = p_request_id;
  if found then
    if v_existing.name <> btrim(p_name) or v_existing.category <> btrim(p_category)
      or v_existing.quantity <> p_quantity or v_existing.purchase_cost <> p_purchase_cost
      or v_existing.purchase_date is distinct from p_purchase_date
      or v_existing.status <> p_status
      or v_existing.asset_code is distinct from nullif(btrim(coalesce(p_asset_code,'')),'')
      or v_existing.notes is distinct from nullif(btrim(coalesce(p_notes,'')),'') then
      raise exception 'This asset request already exists with different details';
    end if;
    return v_existing.id;
  end if;

  insert into public.assets(
    name, category, quantity, purchase_cost, paid_amount, purchase_date,
    status, asset_code, notes, create_request_id
  ) values (
    btrim(p_name), btrim(p_category), p_quantity, p_purchase_cost, 0,
    p_purchase_date, p_status, nullif(btrim(coalesce(p_asset_code,'')),''),
    nullif(btrim(coalesce(p_notes,'')),''), p_request_id
  ) returning id into v_id;

  if p_paid_now_cents > 0 then
    perform public.record_asset_payment(
      v_id, p_paid_now_cents, p_payment_date, p_payment_method,
      p_request_id, 'Initial payment'
    );
  end if;
  return v_id;
end $$;

revoke all on function public.record_asset_payment(uuid,bigint,date,text,uuid,text)
  from public, anon;
revoke all on function public.create_asset_with_payment(uuid,text,text,integer,numeric,bigint,date,text,date,text,text,text)
  from public, anon;
grant execute on function public.record_asset_payment(uuid,bigint,date,text,uuid,text)
  to authenticated;
grant execute on function public.create_asset_with_payment(uuid,text,text,integer,numeric,bigint,date,text,date,text,text,text)
  to authenticated;

-- Asset purchase payments are linked to a fixed-asset record and must be
-- corrected through that workflow, not voided as unrelated expenses.
create or replace function private.prevent_asset_payment_void()
returns trigger
language plpgsql security definer
set search_path = public, pg_temp
as $$ begin
  if old.voided_at is null and new.voided_at is not null
    and exists (select 1 from public.asset_payments where finance_entry_id = old.id) then
    raise exception 'Asset purchase expenses are managed from the Assets page';
  end if;
  return new;
end $$;
revoke all on function private.prevent_asset_payment_void() from public, anon, authenticated;
drop trigger if exists prevent_asset_payment_void on public.finance_entries;
create trigger prevent_asset_payment_void
before update of voided_at on public.finance_entries
for each row execute function private.prevent_asset_payment_void();

notify pgrst, 'reload schema';
commit;
