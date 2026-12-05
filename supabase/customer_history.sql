-- Optional customer history. It stays completely dormant until the owner
-- enables it in Business Profile settings.
begin;

alter table public.admin_profile
  add column if not exists customer_history_enabled boolean not null default false;

-- Keep the existing profile RPC compatible with the new settings toggle.
create or replace function public.save_admin_profile(
  p_restaurant_name text, p_owner_name text, p_owner_email text, p_phone text,
  p_report_recipient_email text, p_daily_report_enabled boolean,
  p_daily_report_time text default '23:59', p_send_sales boolean default true,
  p_send_expenses boolean default true, p_send_inventory boolean default true,
  p_resend_api_key text default '', p_customer_history_enabled boolean default false
) returns jsonb language plpgsql security definer set search_path=public as $$
declare v_id uuid; v_row record;
begin
  select id into v_id from public.admin_profile limit 1;
  if v_id is null then
    insert into public.admin_profile(
      restaurant_name,owner_name,owner_email,phone,report_recipient_email,
      daily_report_enabled,daily_report_time,send_sales,send_expenses,
      send_inventory,resend_api_key,customer_history_enabled,updated_at
    ) values(
      coalesce(btrim(p_restaurant_name),'Thal Arana Restaurant'),btrim(p_owner_name),
      btrim(p_owner_email),btrim(p_phone),btrim(p_report_recipient_email),
      coalesce(p_daily_report_enabled,true),coalesce(p_daily_report_time,'23:59'),
      coalesce(p_send_sales,true),coalesce(p_send_expenses,true),
      coalesce(p_send_inventory,true),btrim(p_resend_api_key),
      coalesce(p_customer_history_enabled,false),now()
    ) returning * into v_row;
  else
    update public.admin_profile set
      restaurant_name=coalesce(btrim(p_restaurant_name),'Thal Arana Restaurant'),
      owner_name=btrim(p_owner_name), owner_email=btrim(p_owner_email),
      phone=btrim(p_phone), report_recipient_email=btrim(p_report_recipient_email),
      daily_report_enabled=coalesce(p_daily_report_enabled,true),
      daily_report_time=coalesce(p_daily_report_time,'23:59'),
      send_sales=coalesce(p_send_sales,true), send_expenses=coalesce(p_send_expenses,true),
      send_inventory=coalesce(p_send_inventory,true), resend_api_key=btrim(p_resend_api_key),
      customer_history_enabled=coalesce(p_customer_history_enabled,false), updated_at=now()
    where id=v_id returning * into v_row;
  end if;
  return to_jsonb(v_row);
end $$;

create table if not exists public.customers (
  id uuid primary key default gen_random_uuid(),
  phone text not null unique check (length(phone) between 7 and 24),
  created_at timestamptz not null default now(),
  last_order_at timestamptz null
);
alter table public.orders add column if not exists customer_id uuid
  null references public.customers(id) on delete set null;
create index if not exists orders_customer_created_idx
  on public.orders(customer_id, created_at desc) where customer_id is not null;

alter table public.customers enable row level security;
grant select, insert, update on public.customers to anon, authenticated;
drop policy if exists customers_read on public.customers;
create policy customers_read on public.customers for select to anon, authenticated using (true);
drop policy if exists customers_insert on public.customers;
create policy customers_insert on public.customers for insert to anon, authenticated with check (true);
drop policy if exists customers_update on public.customers;
create policy customers_update on public.customers for update to anon, authenticated using (true) with check (true);

create or replace function public.link_order_customer(
  p_order_number integer, p_phone text
) returns jsonb language plpgsql security invoker set search_path=public as $$
declare v_phone text := regexp_replace(coalesce(p_phone,''), '[^0-9+]', '', 'g');
declare v_customer public.customers%rowtype;
begin
  if not coalesce((select customer_history_enabled from public.admin_profile limit 1), false) then
    raise exception 'Customer history is disabled';
  end if;
  if p_order_number is null or length(v_phone) < 7 or length(v_phone) > 24 then
    raise exception 'Enter a valid customer phone number';
  end if;
  insert into public.customers(phone,last_order_at) values(v_phone,now())
    on conflict(phone) do update set last_order_at=excluded.last_order_at
    returning * into v_customer;
  update public.orders set customer_id=v_customer.id
    where order_number=p_order_number and status='completed';
  if not found then raise exception 'Completed order not found'; end if;
  return jsonb_build_object('id',v_customer.id,'phone',v_customer.phone);
end $$;
grant execute on function public.link_order_customer(integer,text) to anon, authenticated;

create or replace function public.get_customer_history(p_phone text)
returns table(order_number integer, created_at timestamptz, total_amount numeric, order_type text)
language sql stable security invoker set search_path=public as $$
  select o.order_number,o.created_at,o.total_amount,o.order_type
  from public.orders o join public.customers c on c.id=o.customer_id
  where c.phone=regexp_replace(coalesce(p_phone,''), '[^0-9+]', '', 'g')
  order by o.created_at desc limit 30;
$$;
grant execute on function public.get_customer_history(text) to anon, authenticated;
notify pgrst, 'reload schema';
commit;
