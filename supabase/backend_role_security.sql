-- Final hardening migration. Apply only after all current schema scripts,
-- including admin_profile_and_email.sql, admin_settings_extended.sql,
-- customer_history.sql, report_settings.sql, daily_report_email_automation.sql,
-- party_item_surcharges.sql, cashier_shift_names.sql, void_orders_audit.sql,
-- and discount_audit.sql.
-- Assign auth.users UUIDs in private.staff_roles after applying this script.
begin;

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
grant usage on schema private to authenticated;

create table if not exists private.staff_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (role in ('admin', 'cashier')),
  created_at timestamptz not null default now()
);
create table if not exists private.admin_pin_secrets (
  singleton boolean primary key default true check (singleton),
  pin_hash text not null,
  updated_at timestamptz not null default now()
);
create table if not exists private.admin_pin_sessions (
  user_id uuid primary key references auth.users(id) on delete cascade,
  verified_until timestamptz not null,
  failed_attempts integer not null default 0,
  locked_until timestamptz,
  auth_session_id text not null default ''
);
alter table private.admin_pin_sessions add column if not exists auth_session_id text not null default '';
revoke all on all tables in schema private from public, anon, authenticated;

create or replace function private.current_staff_role()
returns text language sql stable security definer
set search_path = private, auth, pg_temp as $$
  select role from private.staff_roles where user_id = auth.uid()
$$;
create or replace function private.is_staff()
returns boolean language sql stable security definer
set search_path = private, auth, pg_temp as $$
  select private.current_staff_role() in ('admin', 'cashier')
$$;
create or replace function private.is_admin()
returns boolean language sql stable security definer
set search_path = private, auth, pg_temp as $$
  select private.current_staff_role() = 'admin'
$$;
create or replace function private.is_admin_session()
returns boolean language sql stable security definer
set search_path = private, auth, pg_temp as $$
  select private.current_staff_role() = 'admin'
    and (
      not exists (select 1 from private.admin_pin_secrets where singleton)
      or exists (
        select 1 from private.admin_pin_sessions s
        where s.user_id = auth.uid() and s.verified_until > now()
          and s.auth_session_id = coalesce(auth.jwt()->>'session_id','')
      )
    )
$$;
revoke all on function private.current_staff_role() from public, anon;
revoke all on function private.is_staff() from public, anon;
revoke all on function private.is_admin() from public, anon;
revoke all on function private.is_admin_session() from public, anon;
grant execute on function private.current_staff_role() to authenticated;
grant execute on function private.is_staff() to authenticated;
grant execute on function private.is_admin() to authenticated;
grant execute on function private.is_admin_session() to authenticated;

create or replace function public.current_staff_role()
returns text language sql stable security definer
set search_path = private, auth, pg_temp as $$
  select private.current_staff_role()
$$;
create or replace function public.verify_admin_pin(p_pin text)
returns boolean language plpgsql security definer
set search_path = public, private, extensions, auth, pg_temp as $$
declare v_hash text; v_session private.admin_pin_sessions%rowtype;
begin
  if auth.uid() is null or private.current_staff_role() <> 'admin' then
    raise exception 'Admin account required';
  end if;
  if coalesce(auth.jwt()->>'session_id','') = '' then
    raise exception 'A valid authenticated session is required';
  end if;
  select * into v_session from private.admin_pin_sessions
    where user_id = auth.uid() for update;
  if found and v_session.locked_until > now() then
    raise exception 'Too many PIN attempts. Try again later';
  end if;
  select pin_hash into v_hash from private.admin_pin_secrets where singleton;
  if v_hash is null then
    raise exception 'ADMIN_PIN_NOT_CONFIGURED';
  end if;
  if coalesce(p_pin, '') !~ '^[0-9]{6}$'
     or crypt(p_pin, v_hash) <> v_hash then
    insert into private.admin_pin_sessions(user_id, verified_until, failed_attempts, locked_until, auth_session_id)
      values (auth.uid(), now(), 1, null, coalesce(auth.jwt()->>'session_id',''))
    on conflict (user_id) do update set
      failed_attempts = case when private.admin_pin_sessions.locked_until <= now()
        then 1 else private.admin_pin_sessions.failed_attempts + 1 end,
      locked_until = case when private.admin_pin_sessions.failed_attempts >= 4
        then now() + interval '30 seconds' else null end,
      verified_until = now();
    return false;
  end if;
  insert into private.admin_pin_sessions(user_id, verified_until, failed_attempts, locked_until, auth_session_id)
  values (auth.uid(), now() + interval '5 minutes', 0, null, coalesce(auth.jwt()->>'session_id',''))
  on conflict (user_id) do update set
    verified_until = excluded.verified_until, failed_attempts = 0, locked_until = null,
    auth_session_id = excluded.auth_session_id;
  return true;
end $$;
create or replace function public.set_admin_pin(p_pin text)
returns void language plpgsql security definer
set search_path = public, private, extensions, auth, pg_temp as $$
begin
  if auth.uid() is null or private.current_staff_role() <> 'admin' then
    raise exception 'Admin account required';
  end if;
  if coalesce(p_pin, '') !~ '^[0-9]{6}$' then raise exception 'PIN must be exactly six digits'; end if;
  if exists (select 1 from private.admin_pin_secrets where singleton)
     and not private.is_admin_session() then
    raise exception 'Verify the current Admin PIN before changing it';
  end if;
  insert into private.admin_pin_secrets(singleton, pin_hash, updated_at)
  values (true, crypt(p_pin, gen_salt('bf', 12)), now())
  on conflict (singleton) do update set pin_hash = excluded.pin_hash, updated_at = now();
  update private.admin_pin_sessions set verified_until = now() where user_id = auth.uid();
end $$;
create or replace function public.admin_pin_enabled()
returns boolean language plpgsql stable security definer
set search_path = public, private, auth, pg_temp as $$
begin
  if auth.uid() is null or private.current_staff_role() <> 'admin' then
    raise exception 'Admin account required';
  end if;
  return exists (select 1 from private.admin_pin_secrets where singleton);
end $$;
create or replace function public.disable_admin_pin()
returns void language plpgsql security definer
set search_path = public, private, auth, pg_temp as $$
begin
  if auth.uid() is null or private.current_staff_role() <> 'admin' then
    raise exception 'Admin account required';
  end if;
  if exists (select 1 from private.admin_pin_secrets where singleton)
     and not private.is_admin_session() then
    raise exception 'Verify the current Admin PIN before disabling it';
  end if;
  delete from private.admin_pin_secrets where singleton;
  delete from private.admin_pin_sessions;
end $$;
revoke all on function public.current_staff_role() from public, anon;
revoke all on function public.verify_admin_pin(text) from public, anon;
revoke all on function public.set_admin_pin(text) from public, anon;
revoke all on function public.admin_pin_enabled() from public, anon;
revoke all on function public.disable_admin_pin() from public, anon;
grant execute on function public.current_staff_role() to authenticated;
grant execute on function public.verify_admin_pin(text) to authenticated;
grant execute on function public.set_admin_pin(text) to authenticated;
grant execute on function public.admin_pin_enabled() to authenticated;
grant execute on function public.disable_admin_pin() to authenticated;

create or replace function public.log_order_discount_safe(
  p_order_number integer, p_discount_cents bigint, p_reason text,
  p_event_id uuid, p_actor_label text default 'POS staff'
) returns uuid language plpgsql security definer
set search_path = public, private, auth, pg_temp as $$
declare v_order public.orders%rowtype; v_log_id uuid;
begin
  if not private.is_admin_session() then raise exception 'Verified Admin session required'; end if;
  if p_order_number is null or p_discount_cents is null or p_discount_cents <= 0
     or p_event_id is null or length(trim(coalesce(p_reason,''))) not between 1 and 160 then
    raise exception 'A valid discounted order and reason are required';
  end if;
  select * into v_order from public.orders
    where order_number=p_order_number and status='completed';
  if not found or round(v_order.discount_amount*100)::bigint<>p_discount_cents then
    raise exception 'The saved order discount does not match the audit request';
  end if;
  insert into public.audit_logs(event_id,event_type,order_id,actor_id,actor_role,
      actor_label,amount_cents,reason,details)
    values(p_event_id,'discount_applied',v_order.id,auth.uid(),'admin',
      coalesce(auth.jwt()->>'email','Admin'),p_discount_cents,trim(p_reason),
      jsonb_build_object('order_number',v_order.order_number,
        'discount_amount',v_order.discount_amount,
        'payment_method',v_order.payment_method,'order_type',v_order.order_type))
    on conflict(event_id) do nothing returning id into v_log_id;
  if v_log_id is null then select id into v_log_id from public.audit_logs where event_id=p_event_id; end if;
  return v_log_id;
end $$;
revoke all on function public.log_order_discount_safe(integer,bigint,text,uuid,text) from public, anon;
grant execute on function public.log_order_discount_safe(integer,bigint,text,uuid,text) to authenticated;

-- A cashier may use the existing transactional checkout RPCs. The functions
-- keep their validation/idempotency logic, while these guards enforce staff
-- identity and Admin-only discount edits at the database boundary.
create or replace function private.guard_order_write()
returns trigger language plpgsql security invoker
set search_path = public, private, auth, pg_temp as $$
begin
  if not private.is_staff() then raise exception 'Assigned staff account required'; end if;
  if tg_op = 'UPDATE' and (
       new.discount_amount is distinct from old.discount_amount
       or new.status is distinct from old.status
     ) and not private.is_admin_session() then
    raise exception 'Verified Admin session required for bill changes';
  end if;
  if coalesce(new.discount_amount,0) > 0 and not private.is_admin_session() then
    raise exception 'Verified Admin session required to apply a discount';
  end if;
  return new;
end $$;
drop trigger if exists backend_guard_order_write on public.orders;
create trigger backend_guard_order_write before insert or update on public.orders
for each row execute function private.guard_order_write();

-- Keep the established atomic checkout implementations unchanged. Running
-- them with the owner role lets their existing transactional writes pass the
-- stricter table policies; the order trigger above still validates auth.uid().
do $$ declare r record; begin
  for r in select p.oid::regprocedure as signature from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname like 'checkout_order%'
  loop
    execute format('alter function %s security definer', r.signature);
    execute format('alter function %s set search_path to public, private, extensions, pg_temp', r.signature);
  end loop;
end $$;

-- Restrictive operation policies compose with the development policies above:
-- assigned Cashiers retain normal sales, while sensitive direct writes require
-- a PIN-verified Admin session. Checkout RPCs are the controlled exception.
do $$ declare r record; begin
  for r in select * from (values
    ('items'), ('categories'), ('finance_categories'), ('finance_entries'),
    ('suppliers'), ('supplier_purchases'), ('supplier_purchase_items'),
    ('supplier_payments'), ('supplier_returns'), ('supplier_return_items'),
    ('stock_adjustments'), ('item_stock_price_batches'), ('item_modifiers'),
    ('order_voids'), ('order_corrections'), ('item_price_changes')
  ) as t(tablename)
  loop
    if to_regclass('public.' || r.tablename) is not null then
      execute format('drop policy if exists backend_admin_insert on public.%I', r.tablename);
      execute format('drop policy if exists backend_admin_update on public.%I', r.tablename);
      execute format('drop policy if exists backend_admin_delete on public.%I', r.tablename);
      execute format('create policy backend_admin_insert on public.%I as restrictive for insert to authenticated with check (private.is_admin_session())', r.tablename);
      execute format('create policy backend_admin_update on public.%I as restrictive for update to authenticated using (private.is_admin_session()) with check (private.is_admin_session())', r.tablename);
      execute format('create policy backend_admin_delete on public.%I as restrictive for delete to authenticated using (private.is_admin_session())', r.tablename);
    end if;
  end loop;
end $$;
drop policy if exists backend_admin_order_update on public.orders;
create policy backend_admin_order_update on public.orders as restrictive
  for update to authenticated using (private.is_admin_session())
  with check (private.is_admin_session());
drop policy if exists backend_admin_order_insert on public.orders;
create policy backend_admin_order_insert on public.orders as restrictive
  for insert to authenticated with check (private.is_admin_session());
drop policy if exists backend_admin_order_delete on public.orders;
create policy backend_admin_order_delete on public.orders as restrictive
  for delete to authenticated using (private.is_admin_session());
drop policy if exists backend_admin_order_line_insert on public.order_items;
create policy backend_admin_order_line_insert on public.order_items as restrictive
  for insert to authenticated with check (private.is_admin_session());
drop policy if exists backend_admin_order_line_update on public.order_items;
create policy backend_admin_order_line_update on public.order_items as restrictive
  for update to authenticated using (private.is_admin_session())
  with check (private.is_admin_session());
drop policy if exists backend_admin_order_line_delete on public.order_items;
create policy backend_admin_order_line_delete on public.order_items as restrictive
  for delete to authenticated using (private.is_admin_session());

do $$ declare v_table record; begin
  for v_table in select * from (values
    ('audit_logs'), ('order_voids'), ('order_corrections'), ('item_price_changes'),
    ('stock_adjustments'), ('finance_entries'), ('finance_categories'),
    ('suppliers'), ('supplier_purchases'), ('supplier_purchase_items'),
    ('supplier_payments'), ('supplier_returns'), ('supplier_return_items')
  ) as t(tablename)
  loop
    if to_regclass('public.' || v_table.tablename) is not null then
      execute format('drop policy if exists backend_admin_read on public.%I', v_table.tablename);
      execute format('create policy backend_admin_read on public.%I as restrictive for select to authenticated using (private.is_admin())', v_table.tablename);
    end if;
  end loop;
end $$;

-- Remove the development anonymous API path after all development scripts ran.
revoke all on all tables in schema public from public, anon;
revoke all on all sequences in schema public from public, anon;
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
alter default privileges in schema public revoke execute on functions from public, anon;

-- Existing permissive policies are additionally constrained to assigned staff.
do $$ declare v_table record; v_policy record; begin
  for v_table in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', v_table.tablename);
    for v_policy in select p.polname from pg_policy p
      join pg_class c on c.oid=p.polrelid
      join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and c.relname=v_table.tablename
        and (0 = any(p.polroles) or (select oid from pg_roles where rolname='anon') = any(p.polroles))
    loop
      execute format('drop policy if exists %I on public.%I', v_policy.polname, v_table.tablename);
    end loop;
    execute format('drop policy if exists backend_staff_only on public.%I', v_table.tablename);
    execute format('drop policy if exists backend_staff_allow on public.%I', v_table.tablename);
    execute format(
      'create policy backend_staff_allow on public.%I for all to authenticated using (private.is_staff()) with check (private.is_staff())',
      v_table.tablename
    );
    execute format(
      'create policy backend_staff_only on public.%I as restrictive for all to authenticated using (private.is_staff()) with check (private.is_staff())',
      v_table.tablename
    );
  end loop;
end $$;

-- Remove authenticated access to the daily scheduler's service-role RPCs.
revoke all on function public.claim_daily_report_delivery(date,text) from public, anon, authenticated;
revoke all on function public.finish_daily_report_delivery(date,boolean,text,text) from public, anon, authenticated;

-- If the optional party surcharge feature is installed, run its setter as the
-- caller so the Admin-session RLS rule on items is enforced. Some deployments
-- do not have this optional function.
do $$ begin
  if to_regprocedure('public.set_item_party_surcharge(uuid,numeric)') is not null then
    execute 'alter function public.set_item_party_surcharge(uuid,numeric) security invoker';
    execute 'alter function public.set_item_party_surcharge(uuid,numeric) set search_path to public, private, pg_temp';
  end if;
end $$;

-- The shift-name lookup remains available to staff but cannot expose auth
-- metadata to newly-created/unassigned Auth accounts.
create or replace function public.get_cashier_shift_names(p_user_ids uuid[])
returns table(user_id uuid, display_name text)
language sql stable security definer
set search_path = public, private, auth, pg_temp as $$
  select u.id,
    coalesce(nullif(btrim(u.raw_user_meta_data->>'display_name'), ''),
      nullif(btrim(u.raw_user_meta_data->>'full_name'), ''),
      nullif(btrim(u.raw_user_meta_data->>'name'), '')) as display_name
  from auth.users u
  where private.is_staff() and u.id = any(p_user_ids)
    and exists (select 1 from public.cashier_shifts s where s.opened_by = u.id)
    and coalesce(nullif(btrim(u.raw_user_meta_data->>'display_name'), ''),
      nullif(btrim(u.raw_user_meta_data->>'full_name'), ''),
      nullif(btrim(u.raw_user_meta_data->>'name'), '')) is not null;
$$;
revoke all on function public.get_cashier_shift_names(uuid[]) from public, anon;
grant execute on function public.get_cashier_shift_names(uuid[]) to authenticated;

-- Remove sensitive plaintext values and make the profile RPCs role/PIN checked.
alter table public.admin_profile drop column if exists resend_api_key;
alter table public.admin_profile drop column if exists admin_pin;
revoke all on public.admin_profile from anon, authenticated;

create or replace function public.get_admin_profile_safe()
returns jsonb language plpgsql security definer
set search_path = public, private, auth, pg_temp as $$
declare v_row public.admin_profile%rowtype;
begin
  if not private.is_staff() then raise exception 'Staff account required'; end if;
  select * into v_row from public.admin_profile limit 1;
  if not found then
    insert into public.admin_profile(restaurant_name) values ('Thal Arana Restaurant') returning * into v_row;
  end if;
  return to_jsonb(v_row);
end $$;

create or replace function public.save_admin_profile_safe(
  p_restaurant_name text, p_owner_name text, p_owner_email text, p_phone text,
  p_report_recipient_email text, p_daily_report_enabled boolean,
  p_daily_report_time text, p_send_sales boolean, p_send_expenses boolean,
  p_send_inventory boolean, p_customer_history_enabled boolean,
  p_low_stock_threshold integer, p_expiry_warning_days integer,
  p_supplier_credit_days integer, p_default_order_type text,
  p_default_payment_method text, p_ask_cash_tender boolean, p_auto_print_kot boolean
) returns jsonb language plpgsql security definer
set search_path = public, private, auth, pg_temp as $$
declare v_row public.admin_profile%rowtype;
begin
  if not private.is_admin_session() then raise exception 'Verified Admin session required'; end if;
  update public.admin_profile set
    restaurant_name = coalesce(nullif(btrim(p_restaurant_name), ''), 'Thal Arana Restaurant'),
    owner_name = coalesce(btrim(p_owner_name), ''), owner_email = coalesce(btrim(p_owner_email), ''),
    phone = coalesce(btrim(p_phone), ''), report_recipient_email = coalesce(btrim(p_report_recipient_email), ''),
    daily_report_enabled = coalesce(p_daily_report_enabled, true),
    daily_report_time = coalesce(nullif(btrim(p_daily_report_time), ''), '23:59'),
    send_sales = coalesce(p_send_sales, true), send_expenses = coalesce(p_send_expenses, true),
    send_inventory = coalesce(p_send_inventory, true),
    customer_history_enabled = coalesce(p_customer_history_enabled, false),
    low_stock_threshold = greatest(0, coalesce(p_low_stock_threshold, 5)),
    expiry_warning_days = greatest(1, coalesce(p_expiry_warning_days, 30)),
    supplier_credit_days = greatest(1, coalesce(p_supplier_credit_days, 3)),
    default_order_type = case when p_default_order_type in ('takeaway','dining','party') then p_default_order_type else 'takeaway' end,
    default_payment_method = case when p_default_payment_method in ('cash','card','transfer') then p_default_payment_method else 'cash' end,
    ask_cash_tender = coalesce(p_ask_cash_tender, true), auto_print_kot = coalesce(p_auto_print_kot, true),
    updated_at = now()
  returning * into v_row;
  if not found then raise exception 'Admin profile is not initialized'; end if;
  return to_jsonb(v_row);
end $$;
do $$ declare r record; begin
  for r in select p.oid::regprocedure as signature from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname in ('get_admin_profile','save_admin_profile')
  loop execute format('revoke all on function %s from public, anon, authenticated', r.signature); end loop;
end $$;
revoke all on function public.get_admin_profile_safe() from public, anon;
revoke all on function public.save_admin_profile_safe(text,text,text,text,text,boolean,text,boolean,boolean,boolean,boolean,integer,integer,integer,text,text,boolean,boolean) from public, anon;
grant execute on function public.get_admin_profile_safe() to authenticated;
grant execute on function public.save_admin_profile_safe(text,text,text,text,text,boolean,text,boolean,boolean,boolean,boolean,integer,integer,integer,text,text,boolean,boolean) to authenticated;

create or replace function public.save_report_presentation_safe(p_settings jsonb)
returns void language plpgsql security definer
set search_path = public, private, auth, pg_temp as $$
declare
  v_profile_id uuid;
begin
  if not private.is_admin() then raise exception 'Admin account required'; end if;
  if jsonb_typeof(p_settings) <> 'object'
     or not (p_settings ?| array[
       'report_charts_enabled', 'report_chart_placement', 'report_show_logo',
       'report_header_title', 'report_header_subtitle', 'report_footer_note'
     ])
     or (p_settings ? 'report_charts_enabled' and jsonb_typeof(p_settings->'report_charts_enabled') <> 'boolean')
     or (p_settings ? 'report_show_logo' and jsonb_typeof(p_settings->'report_show_logo') <> 'boolean')
     or (p_settings ? 'report_chart_placement' and (jsonb_typeof(p_settings->'report_chart_placement') <> 'string' or p_settings->>'report_chart_placement' not in ('inline','separate')))
     or (p_settings ? 'report_header_title' and (jsonb_typeof(p_settings->'report_header_title') <> 'string' or length(p_settings->>'report_header_title') > 120))
     or (p_settings ? 'report_header_subtitle' and (jsonb_typeof(p_settings->'report_header_subtitle') <> 'string' or length(p_settings->>'report_header_subtitle') > 240))
     or (p_settings ? 'report_footer_note' and (jsonb_typeof(p_settings->'report_footer_note') <> 'string' or length(p_settings->>'report_footer_note') > 500)) then
    raise exception 'Invalid report presentation settings';
  end if;
  select id into v_profile_id
  from public.admin_profile
  order by updated_at desc, id
  limit 1;
  if v_profile_id is null then
    raise exception 'Admin profile is not initialized';
  end if;
  update public.admin_profile set
    report_charts_enabled = case when p_settings ? 'report_charts_enabled' then (p_settings->>'report_charts_enabled')::boolean else report_charts_enabled end,
    report_chart_placement = case when p_settings ? 'report_chart_placement' then p_settings->>'report_chart_placement' else report_chart_placement end,
    report_show_logo = case when p_settings ? 'report_show_logo' then (p_settings->>'report_show_logo')::boolean else report_show_logo end,
    report_header_title = case when p_settings ? 'report_header_title' then p_settings->>'report_header_title' else report_header_title end,
    report_header_subtitle = case when p_settings ? 'report_header_subtitle' then p_settings->>'report_header_subtitle' else report_header_subtitle end,
    report_footer_note = case when p_settings ? 'report_footer_note' then p_settings->>'report_footer_note' else report_footer_note end,
    updated_at = now()
  where id = v_profile_id;
  if not found then raise exception 'Admin profile is not initialized'; end if;
end $$;
revoke all on function public.save_report_presentation_safe(jsonb) from public, anon;
grant execute on function public.save_report_presentation_safe(jsonb) to authenticated;

-- The discount audit identity comes from the authenticated database session.
revoke all on function public.log_order_discount(integer,bigint,text,uuid,text,text) from public, anon, authenticated;
revoke all on public.audit_logs from anon;
drop policy if exists audit_logs_read_staff on public.audit_logs;
create policy audit_logs_read_staff on public.audit_logs for select to authenticated using (private.is_staff());

notify pgrst, 'reload schema';
commit;
