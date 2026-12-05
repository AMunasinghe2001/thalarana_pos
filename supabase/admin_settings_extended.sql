-- Extend admin_profile with configurable thresholds, POS defaults, and security PIN.
begin;

alter table public.admin_profile
  add column if not exists low_stock_threshold integer not null default 5,
  add column if not exists expiry_warning_days integer not null default 30,
  add column if not exists supplier_credit_days integer not null default 3,
  add column if not exists default_order_type text not null default 'takeaway',
  add column if not exists default_payment_method text not null default 'cash',
  add column if not exists ask_cash_tender boolean not null default true,
  add column if not exists auto_print_kot boolean not null default true,
  add column if not exists admin_pin text not null default '';

create or replace function public.save_admin_profile(
  p_restaurant_name text,
  p_owner_name text,
  p_owner_email text,
  p_phone text,
  p_report_recipient_email text,
  p_daily_report_enabled boolean,
  p_daily_report_time text,
  p_send_sales boolean,
  p_send_expenses boolean,
  p_send_inventory boolean,
  p_customer_history_enabled boolean default false,
  p_resend_api_key text default '',
  p_low_stock_threshold integer default 5,
  p_expiry_warning_days integer default 30,
  p_supplier_credit_days integer default 3,
  p_default_order_type text default 'takeaway',
  p_default_payment_method text default 'cash',
  p_ask_cash_tender boolean default true,
  p_auto_print_kot boolean default true,
  p_admin_pin text default ''
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_row public.admin_profile;
begin
  select id into v_id from public.admin_profile limit 1;
  if v_id is null then
    insert into public.admin_profile (
      restaurant_name, owner_name, owner_email, phone,
      report_recipient_email, daily_report_enabled, daily_report_time,
      send_sales, send_expenses, send_inventory, customer_history_enabled,
      resend_api_key, low_stock_threshold, expiry_warning_days,
      supplier_credit_days, default_order_type, default_payment_method,
      ask_cash_tender, auto_print_kot, admin_pin
    ) values (
      coalesce(nullif(btrim(p_restaurant_name), ''), 'Thal Arana Restaurant'),
      coalesce(btrim(p_owner_name), ''),
      coalesce(btrim(p_owner_email), ''),
      coalesce(btrim(p_phone), ''),
      coalesce(btrim(p_report_recipient_email), ''),
      coalesce(p_daily_report_enabled, true),
      coalesce(nullif(btrim(p_daily_report_time), ''), '23:59'),
      coalesce(p_send_sales, true),
      coalesce(p_send_expenses, true),
      coalesce(p_send_inventory, true),
      coalesce(p_customer_history_enabled, false),
      coalesce(btrim(p_resend_api_key), ''),
      greatest(0, coalesce(p_low_stock_threshold, 5)),
      greatest(1, coalesce(p_expiry_warning_days, 30)),
      greatest(1, coalesce(p_supplier_credit_days, 3)),
      case when p_default_order_type in ('takeaway', 'dining', 'party') then p_default_order_type else 'takeaway' end,
      case when p_default_payment_method in ('cash', 'card', 'transfer') then p_default_payment_method else 'cash' end,
      coalesce(p_ask_cash_tender, true),
      coalesce(p_auto_print_kot, true),
      coalesce(btrim(p_admin_pin), '')
    ) returning * into v_row;
  else
    update public.admin_profile set
      restaurant_name = coalesce(nullif(btrim(p_restaurant_name), ''), 'Thal Arana Restaurant'),
      owner_name = coalesce(btrim(p_owner_name), ''),
      owner_email = coalesce(btrim(p_owner_email), ''),
      phone = coalesce(btrim(p_phone), ''),
      report_recipient_email = coalesce(btrim(p_report_recipient_email), ''),
      daily_report_enabled = coalesce(p_daily_report_enabled, true),
      daily_report_time = coalesce(nullif(btrim(p_daily_report_time), ''), '23:59'),
      send_sales = coalesce(p_send_sales, true),
      send_expenses = coalesce(p_send_expenses, true),
      send_inventory = coalesce(p_send_inventory, true),
      customer_history_enabled = coalesce(p_customer_history_enabled, false),
      resend_api_key = coalesce(btrim(p_resend_api_key), ''),
      low_stock_threshold = greatest(0, coalesce(p_low_stock_threshold, 5)),
      expiry_warning_days = greatest(1, coalesce(p_expiry_warning_days, 30)),
      supplier_credit_days = greatest(1, coalesce(p_supplier_credit_days, 3)),
      default_order_type = case when p_default_order_type in ('takeaway', 'dining', 'party') then p_default_order_type else 'takeaway' end,
      default_payment_method = case when p_default_payment_method in ('cash', 'card', 'transfer') then p_default_payment_method else 'cash' end,
      ask_cash_tender = coalesce(p_ask_cash_tender, true),
      auto_print_kot = coalesce(p_auto_print_kot, true),
      admin_pin = coalesce(btrim(p_admin_pin), ''),
      updated_at = now()
    where id = v_id
    returning * into v_row;
  end if;
  return to_jsonb(v_row);
end $$;

commit;
