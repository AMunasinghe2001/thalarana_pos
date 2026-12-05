-- Admin profile & email reporting settings table and functions
begin;

create table if not exists public.admin_profile (
  id uuid primary key default gen_random_uuid(),
  restaurant_name text not null default 'Thal Arana Restaurant',
  owner_name text not null default '',
  owner_email text not null default '',
  phone text not null default '',
  report_recipient_email text not null default '',
  daily_report_enabled boolean not null default true,
  daily_report_time text not null default '23:59',
  send_sales boolean not null default true,
  send_expenses boolean not null default true,
  send_inventory boolean not null default true,
  resend_api_key text not null default '',
  updated_at timestamptz not null default now()
);

alter table public.admin_profile enable row level security;

-- Allow read & write for authenticated/anon during development (single restaurant POS device)
drop policy if exists "admin_profile_read" on public.admin_profile;
create policy "admin_profile_read" on public.admin_profile for select using (true);

drop policy if exists "admin_profile_write" on public.admin_profile;
create policy "admin_profile_write" on public.admin_profile for insert with check (true);

drop policy if exists "admin_profile_update" on public.admin_profile;
create policy "admin_profile_update" on public.admin_profile for update using (true);

-- Ensure a single default row exists
insert into public.admin_profile (
  restaurant_name,
  owner_name,
  owner_email,
  phone,
  report_recipient_email,
  daily_report_enabled,
  daily_report_time
)
select
  'Thal Arana Restaurant',
  'Admin',
  '',
  '',
  '',
  true,
  '23:59'
where not exists (select 1 from public.admin_profile);

-- Function to get the single admin profile
create or replace function public.get_admin_profile()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_row record;
begin
  select * into v_row from public.admin_profile limit 1;
  if v_row is null then
    insert into public.admin_profile (restaurant_name) values ('Thal Arana Restaurant') returning * into v_row;
  end if;
  return to_jsonb(v_row);
end $$;

-- Function to save/update the admin profile
create or replace function public.save_admin_profile(
  p_restaurant_name text,
  p_owner_name text,
  p_owner_email text,
  p_phone text,
  p_report_recipient_email text,
  p_daily_report_enabled boolean,
  p_daily_report_time text default '23:59',
  p_send_sales boolean default true,
  p_send_expenses boolean default true,
  p_send_inventory boolean default true,
  p_resend_api_key text default ''
)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
  v_row record;
begin
  select id into v_id from public.admin_profile limit 1;
  if v_id is null then
    insert into public.admin_profile (
      restaurant_name, owner_name, owner_email, phone, report_recipient_email,
      daily_report_enabled, daily_report_time, send_sales, send_expenses, send_inventory, resend_api_key, updated_at
    ) values (
      coalesce(btrim(p_restaurant_name), 'Thal Arana Restaurant'),
      btrim(p_owner_name),
      btrim(p_owner_email),
      btrim(p_phone),
      btrim(p_report_recipient_email),
      coalesce(p_daily_report_enabled, true),
      coalesce(p_daily_report_time, '23:59'),
      coalesce(p_send_sales, true),
      coalesce(p_send_expenses, true),
      coalesce(p_send_inventory, true),
      btrim(p_resend_api_key),
      now()
    ) returning * into v_row;
  else
    update public.admin_profile set
      restaurant_name = coalesce(btrim(p_restaurant_name), 'Thal Arana Restaurant'),
      owner_name = btrim(p_owner_name),
      owner_email = btrim(p_owner_email),
      phone = btrim(p_phone),
      report_recipient_email = btrim(p_report_recipient_email),
      daily_report_enabled = coalesce(p_daily_report_enabled, true),
      daily_report_time = coalesce(p_daily_report_time, '23:59'),
      send_sales = coalesce(p_send_sales, true),
      send_expenses = coalesce(p_send_expenses, true),
      send_inventory = coalesce(p_send_inventory, true),
      resend_api_key = btrim(p_resend_api_key),
      updated_at = now()
    where id = v_id
    returning * into v_row;
  end if;

  return to_jsonb(v_row);
end $$;

notify pgrst, 'reload schema';

commit;
