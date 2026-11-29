-- Cloud daily-report delivery state and idempotency.
-- Apply this file in Supabase SQL Editor before deploying the Edge Function.
begin;

alter table public.admin_profile
  alter column daily_report_time set default '23:59';

-- Move installations that still use the old application default to the new
-- fixed cloud schedule. Explicitly customised times are left unchanged.
update public.admin_profile
set daily_report_time = '23:59', updated_at = now()
where daily_report_time = '23:30';

create table if not exists public.daily_report_deliveries (
  business_date date primary key,
  recipient_email text not null,
  status text not null default 'sending'
    check (status in ('sending', 'sent', 'failed')),
  attempt_count integer not null default 1 check (attempt_count > 0),
  provider_message_id text,
  error_message text,
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.daily_report_deliveries enable row level security;

-- Atomically claim one business date. A completed date can never be claimed
-- again; failed or abandoned (> 15 minutes) attempts may safely retry.
create or replace function public.claim_daily_report_delivery(
  p_business_date date,
  p_recipient_email text
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_inserted integer;
  v_delivery public.daily_report_deliveries%rowtype;
begin
  if p_business_date is null or nullif(btrim(p_recipient_email), '') is null then
    raise exception 'Business date and recipient email are required';
  end if;

  insert into public.daily_report_deliveries (
    business_date, recipient_email, status
  ) values (
    p_business_date, lower(btrim(p_recipient_email)), 'sending'
  ) on conflict (business_date) do nothing;
  get diagnostics v_inserted = row_count;

  if v_inserted = 1 then
    return true;
  end if;

  select * into v_delivery
  from public.daily_report_deliveries
  where business_date = p_business_date
  for update;

  if v_delivery.status = 'sent'
    or (v_delivery.status = 'sending'
        and v_delivery.started_at > now() - interval '15 minutes') then
    return false;
  end if;

  update public.daily_report_deliveries
  set recipient_email = lower(btrim(p_recipient_email)),
      status = 'sending',
      attempt_count = attempt_count + 1,
      provider_message_id = null,
      error_message = null,
      started_at = now(),
      finished_at = null,
      updated_at = now()
  where business_date = p_business_date;

  return true;
end;
$$;

create or replace function public.finish_daily_report_delivery(
  p_business_date date,
  p_success boolean,
  p_provider_message_id text default null,
  p_error_message text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.daily_report_deliveries
  set status = case when coalesce(p_success, false) then 'sent' else 'failed' end,
      provider_message_id = nullif(btrim(p_provider_message_id), ''),
      error_message = case
        when coalesce(p_success, false) then null
        else left(coalesce(nullif(btrim(p_error_message), ''), 'Unknown delivery error'), 2000)
      end,
      finished_at = now(),
      updated_at = now()
  where business_date = p_business_date
    and status = 'sending';
end;
$$;

revoke all on table public.daily_report_deliveries from public, anon, authenticated;
revoke all on function public.claim_daily_report_delivery(date, text)
  from public, anon, authenticated;
revoke all on function public.finish_daily_report_delivery(date, boolean, text, text)
  from public, anon, authenticated;
grant execute on function public.claim_daily_report_delivery(date, text)
  to service_role;
grant execute on function public.finish_daily_report_delivery(date, boolean, text, text)
  to service_role;

notify pgrst, 'reload schema';
commit;
