-- Apply after cashier_shifts.sql. One cash shift may be opened per
-- Asia/Colombo business date, even after that shift has been closed.
-- Existing duplicate days are preserved; legacy rows keep business_date NULL.
begin;

alter table public.cashier_shifts
  add column if not exists business_date date;

create unique index if not exists cashier_shifts_one_business_day_idx
  on public.cashier_shifts(business_date)
  where business_date is not null;
create index if not exists cash_drawer_movements_created_at_idx
  on public.cash_drawer_movements(created_at desc);

create or replace function public.set_cashier_shift_business_date()
returns trigger language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  new.business_date := (new.opened_at at time zone 'Asia/Colombo')::date;
  if exists (
    select 1 from public.cashier_shifts s
    where s.id <> new.id
      and (s.opened_at at time zone 'Asia/Colombo')::date = new.business_date
  ) then
    raise exception 'A cash shift has already been opened for this Sri Lanka business day';
  end if;
  return new;
end $$;

drop trigger if exists cashier_shifts_business_date_guard on public.cashier_shifts;
create trigger cashier_shifts_business_date_guard
  before insert or update of opened_at, business_date on public.cashier_shifts
  for each row execute function public.set_cashier_shift_business_date();

revoke all on function public.set_cashier_shift_business_date() from public;
commit;
