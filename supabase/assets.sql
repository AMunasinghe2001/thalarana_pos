-- Fixed restaurant equipment and property, separate from menu/raw-material stock.
-- Apply after backend_role_security.sql and the current Admin PIN policy scripts.
begin;

do $$ begin
  if to_regprocedure('private.is_admin()') is null
     or to_regprocedure('private.is_admin_session()') is null then
    raise exception 'Apply backend_role_security.sql before assets.sql';
  end if;
end $$;

create table if not exists public.asset_categories (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 80),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

insert into public.asset_categories(name)
select seeded.name
from (values
  ('Kitchenware'), ('Appliances'), ('Furniture'),
  ('POS & Electronics'), ('Other')
) as seeded(name)
where not exists (
  select 1 from public.asset_categories existing
  where lower(btrim(existing.name)) = lower(btrim(seeded.name))
);
create unique index if not exists asset_categories_name_unique
  on public.asset_categories (lower(btrim(name)));

create table if not exists public.assets (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 160),
  category text not null check (category in (
    'Kitchenware', 'Appliances', 'Furniture', 'POS & Electronics', 'Other'
  )),
  quantity integer not null default 1 check (quantity >= 1),
  -- One total historical purchase cost for the quantity recorded above.
  purchase_cost numeric(14,2) not null default 0 check (purchase_cost >= 0),
  purchase_date date,
  status text not null default 'active' check (status in (
    'active', 'under_repair', 'damaged', 'disposed'
  )),
  asset_code text check (asset_code is null or length(btrim(asset_code)) between 1 and 60),
  notes text check (notes is null or length(notes) <= 1000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Category names are now managed from Admin > Assets > Manage asset categories.
-- Drop the original fixed-category check if this script was already applied.
alter table public.assets drop constraint if exists assets_category_check;
insert into public.asset_categories(name)
select distinct btrim(a.category)
from public.assets a
where not exists (
  select 1 from public.asset_categories c
  where lower(btrim(c.name)) = lower(btrim(a.category))
);
create unique index if not exists asset_categories_name_exact_unique
  on public.asset_categories (name);
do $$ begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.assets'::regclass
      and conname = 'assets_category_asset_categories_fkey'
  ) then
    alter table public.assets
      add constraint assets_category_asset_categories_fkey
      foreign key (category) references public.asset_categories(name)
      on update cascade on delete restrict;
  end if;
end $$;

create unique index if not exists assets_asset_code_unique
  on public.assets (lower(btrim(asset_code)))
  where asset_code is not null;
create index if not exists assets_category_name_idx
  on public.assets (category, name);
create index if not exists assets_status_idx
  on public.assets (status);

create or replace function private.touch_assets_updated_at()
returns trigger
language plpgsql
set search_path = pg_catalog
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;
revoke all on function private.touch_assets_updated_at() from public, anon, authenticated;
drop trigger if exists assets_touch_updated_at on public.assets;
create trigger assets_touch_updated_at
before update on public.assets
for each row execute function private.touch_assets_updated_at();
drop trigger if exists asset_categories_touch_updated_at on public.asset_categories;
create trigger asset_categories_touch_updated_at
before update on public.asset_categories
for each row execute function private.touch_assets_updated_at();

alter table public.assets enable row level security;
alter table public.asset_categories enable row level security;
revoke all on public.assets from public, anon;
revoke all on public.asset_categories from public, anon;
grant select, insert, update, delete on public.assets to authenticated;
grant select, insert, update, delete on public.asset_categories to authenticated;

drop policy if exists assets_admin_access on public.assets;
drop policy if exists assets_admin_pin_gate on public.assets;
drop policy if exists assets_admin_read on public.assets;
drop policy if exists assets_admin_read_gate on public.assets;
drop policy if exists assets_admin_insert on public.assets;
drop policy if exists assets_admin_update on public.assets;
drop policy if exists assets_admin_delete on public.assets;
drop policy if exists assets_admin_insert_pin_gate on public.assets;
drop policy if exists assets_admin_update_pin_gate on public.assets;
drop policy if exists assets_admin_delete_pin_gate on public.assets;

-- Admins can keep viewing their records after the short-lived PIN session
-- expires. All mutations still require an Admin PIN session when configured;
-- private.is_admin_session() permits writes when PIN protection is disabled.
create policy assets_admin_read on public.assets
  for select to authenticated using (private.is_admin());
create policy assets_admin_read_gate on public.assets
  as restrictive for select to authenticated using (private.is_admin());
create policy assets_admin_insert on public.assets
  for insert to authenticated with check (private.is_admin());
create policy assets_admin_update on public.assets
  for update to authenticated using (private.is_admin())
  with check (private.is_admin());
create policy assets_admin_delete on public.assets
  for delete to authenticated using (private.is_admin());
create policy assets_admin_insert_pin_gate on public.assets
  as restrictive for insert to authenticated
  with check (private.is_admin_session());
create policy assets_admin_update_pin_gate on public.assets
  as restrictive for update to authenticated
  using (private.is_admin_session())
  with check (private.is_admin_session());
create policy assets_admin_delete_pin_gate on public.assets
  as restrictive for delete to authenticated
  using (private.is_admin_session());

drop policy if exists asset_categories_admin_access on public.asset_categories;
drop policy if exists asset_categories_admin_pin_gate on public.asset_categories;
drop policy if exists asset_categories_admin_read on public.asset_categories;
drop policy if exists asset_categories_admin_read_gate on public.asset_categories;
drop policy if exists asset_categories_admin_insert on public.asset_categories;
drop policy if exists asset_categories_admin_update on public.asset_categories;
drop policy if exists asset_categories_admin_delete on public.asset_categories;
drop policy if exists asset_categories_admin_insert_pin_gate on public.asset_categories;
drop policy if exists asset_categories_admin_update_pin_gate on public.asset_categories;
drop policy if exists asset_categories_admin_delete_pin_gate on public.asset_categories;
create policy asset_categories_admin_read on public.asset_categories
  for select to authenticated using (private.is_admin());
create policy asset_categories_admin_read_gate on public.asset_categories
  as restrictive for select to authenticated using (private.is_admin());
create policy asset_categories_admin_insert on public.asset_categories
  for insert to authenticated with check (private.is_admin());
create policy asset_categories_admin_update on public.asset_categories
  for update to authenticated using (private.is_admin())
  with check (private.is_admin());
create policy asset_categories_admin_delete on public.asset_categories
  for delete to authenticated using (private.is_admin());
create policy asset_categories_admin_insert_pin_gate on public.asset_categories
  as restrictive for insert to authenticated
  with check (private.is_admin_session());
create policy asset_categories_admin_update_pin_gate on public.asset_categories
  as restrictive for update to authenticated
  using (private.is_admin_session())
  with check (private.is_admin_session());
create policy asset_categories_admin_delete_pin_gate on public.asset_categories
  as restrictive for delete to authenticated
  using (private.is_admin_session());

commit;
