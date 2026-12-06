-- Run after business_accounts.sql. Categories are managed separately for
-- other income and expenses; finance_entries.category remains a name snapshot
-- so renaming/archiving never changes historical ledger entries.
begin;

create table if not exists public.finance_categories (
  id uuid primary key default gen_random_uuid(),
  entry_type text not null check (entry_type in ('income', 'expense')),
  name text not null check (length(btrim(name)) between 1 and 80),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index if not exists finance_categories_type_name_idx
  on public.finance_categories(entry_type, lower(name));
-- Keep supplier payments visible as a system expense category.
insert into public.finance_categories(entry_type, name, is_active)
values ('expense', 'Supplier payment', true)
on conflict (entry_type, (lower(name))) do update set is_active = true;
create index if not exists finance_categories_active_idx
  on public.finance_categories(entry_type, name) where is_active;
alter table public.finance_categories enable row level security;

create or replace function public.list_finance_categories(p_type text default null)
returns table(id uuid, entry_type text, name text, is_active boolean)
language plpgsql security invoker set search_path = public as $$
begin
  if p_type is not null and p_type not in ('income', 'expense') then
    raise exception 'Invalid finance category type';
  end if;
  return query
    select c.id, c.entry_type, c.name, c.is_active
    from public.finance_categories c
    where (p_type is null or c.entry_type = p_type)
    order by c.entry_type, c.is_active desc, c.name;
end $$;

create or replace function public.save_finance_category(p_type text, p_name text)
returns uuid language plpgsql security invoker set search_path = public as $$
declare v_id uuid;
begin
  if p_type is null or p_type not in ('income', 'expense') or p_name is null
    or length(btrim(p_name)) not between 1 and 80 then
    raise exception 'Enter a valid category name';
  end if;
  insert into public.finance_categories(entry_type, name)
    values (p_type, btrim(p_name))
    on conflict (entry_type, (lower(name))) do update set is_active = true
    returning id into v_id;
  return v_id;
end $$;

create or replace function public.set_finance_category_active(p_id uuid, p_active boolean)
returns void language plpgsql security invoker set search_path = public as $$
declare v_count integer; v_name text;
begin
  if p_id is null or p_active is null then raise exception 'Invalid category update'; end if;
  select name into v_name from public.finance_categories where id = p_id for update;
  if not found then raise exception 'Category not found or access denied'; end if;
  if lower(v_name) in ('asset purchase', 'supplier payment') then
    raise exception 'System payment categories cannot be archived';
  end if;
  update public.finance_categories set is_active = p_active where id = p_id;
  get diagnostics v_count = row_count;
  if v_count <> 1 then raise exception 'Category not found or access denied'; end if;
end $$;

-- Reject stale/forged category names at the database boundary too.
create or replace function public.add_finance_entry(
  p_date date, p_type text, p_amount_cents bigint, p_category text,
  p_note text default '', p_request_id uuid default gen_random_uuid()
) returns uuid language plpgsql security invoker set search_path = public as $$
declare v_id uuid;
begin
  if p_request_id is null or p_date is null or p_type is null or p_type not in ('income','expense')
    or p_amount_cents is null or p_amount_cents <= 0 or p_amount_cents > 999999999999
    or p_category is null or length(btrim(p_category)) not between 1 and 80
    or length(coalesce(p_note,'')) > 300 then
    raise exception 'Invalid income/expense entry';
  end if;
  if not exists (select 1 from public.finance_categories c
    where c.entry_type = p_type and c.is_active and lower(c.name) = lower(btrim(p_category))) then
    raise exception 'Choose an active category for this entry type';
  end if;
  insert into public.finance_entries(request_id, entry_date, entry_type, amount, category, note)
    values(p_request_id, p_date, p_type, p_amount_cents::numeric / 100, btrim(p_category), btrim(coalesce(p_note,'')))
    on conflict (request_id) do nothing returning id into v_id;
  if v_id is null then
    select id into v_id from public.finance_entries where request_id = p_request_id
      and entry_date = p_date and entry_type = p_type and amount = p_amount_cents::numeric / 100
      and category = btrim(p_category) and note = btrim(coalesce(p_note,''));
    if v_id is null then raise exception 'This save may already exist with different details. Refresh history before retrying'; end if;
  end if;
  return v_id;
end $$;

notify pgrst, 'reload schema';
commit;
