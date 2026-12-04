-- Apply after cashier_shifts.sql, finance_categories.sql and suppliers.sql.
-- One drawer movement can create one finance entry in the same transaction.
-- A linked cash expense is counted as a movement in the drawer, not again as
-- a separate cash expense. Existing unlinked cash expenses retain their tally.
begin;

alter table public.cash_drawer_movements
  add column if not exists request_id uuid not null default gen_random_uuid();
alter table public.cash_drawer_movements
  add column if not exists finance_entry_id uuid references public.finance_entries(id);
create unique index if not exists cash_drawer_movements_request_idx
  on public.cash_drawer_movements(request_id);
create unique index if not exists cash_drawer_movements_finance_idx
  on public.cash_drawer_movements(finance_entry_id)
  where finance_entry_id is not null;

create or replace function public._cashier_shift_totals(p_shift_id uuid, p_as_of timestamptz)
returns jsonb language sql stable security invoker set search_path = public as $$
  with shift as (
    select id, opened_at, opening_cash_cents, closed_at, actual_cash_cents,
      expected_cash_cents, variance_cents
    from public.cashier_shifts where id = p_shift_id and closed_at is null
  ), sales as (
    select coalesce(sum(round(o.total_amount * 100)::bigint),0) as cents,
      count(*)::bigint as order_count
    from public.orders o cross join shift s
    where o.status = 'completed' and o.payment_method = 'cash'
      and o.created_at >= s.opened_at and o.created_at < p_as_of
  ), supplier_out as (
    select coalesce(sum(round(p.amount * 100)::bigint),0) as cents
    from public.supplier_payments p cross join shift s
    where p.payment_method = 'cash_drawer' and p.created_at >= s.opened_at and p.created_at < p_as_of
  ), expense_out as (
    select coalesce(sum(round(e.amount * 100)::bigint),0) as cents
    from public.finance_entries e cross join shift s
    where e.entry_type = 'expense' and e.voided_at is null
      and e.supplier_payment_id is null and e.payment_method = 'cash_drawer'
      and e.created_at >= s.opened_at and e.created_at < p_as_of
      and not exists (
        select 1 from public.cash_drawer_movements m
        where m.finance_entry_id = e.id and m.shift_id = s.id
      )
  ), movement as (
    select coalesce(sum(amount_cents) filter (where movement_type = 'paid_in'),0)::bigint as paid_in,
      coalesce(sum(amount_cents) filter (where movement_type = 'paid_out'),0)::bigint as paid_out
    from public.cash_drawer_movements where shift_id = p_shift_id and created_at < p_as_of
  )
  select jsonb_build_object(
    'id', s.id, 'opened_at', s.opened_at, 'closed_at', s.closed_at,
    'opening_cash_cents', s.opening_cash_cents,
    'cash_sales_cents', sales.cents,
    'cash_order_count', sales.order_count,
    'supplier_cash_out_cents', supplier_out.cents,
    'expense_cash_out_cents', expense_out.cents,
    'paid_in_cents', movement.paid_in, 'paid_out_cents', movement.paid_out,
    'expected_cash_cents', coalesce(s.expected_cash_cents,
      s.opening_cash_cents + sales.cents + movement.paid_in - movement.paid_out
        - supplier_out.cents - expense_out.cents),
    'actual_cash_cents', s.actual_cash_cents, 'variance_cents', s.variance_cents
  )
  from shift s cross join sales cross join supplier_out cross join expense_out cross join movement;
$$;

create or replace function public.record_cash_drawer_transaction(
  p_movement_type text, p_amount_cents bigint, p_reason text,
  p_finance_category text, p_request_id uuid
) returns uuid language plpgsql security invoker set search_path = public as $$
declare
  v_shift uuid;
  v_entry_id uuid;
  v_movement public.cash_drawer_movements%rowtype;
  v_category text;
begin
  if p_request_id is null or p_movement_type is null
    or p_movement_type not in ('paid_in','paid_out')
    or p_amount_cents is null or p_amount_cents <= 0 or p_amount_cents > 999999999999
    or length(btrim(coalesce(p_reason,''))) not between 1 and 120 then
    raise exception 'Enter a valid cash movement and reason';
  end if;
  v_category := nullif(btrim(p_finance_category), '');
  if p_finance_category is not null and v_category is null then
    raise exception 'Choose an active category for this entry type';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('thalarana_cashier_shift_ledger', 0));
  select * into v_movement from public.cash_drawer_movements where request_id = p_request_id;
  if found then
    if v_movement.movement_type <> p_movement_type
      or v_movement.amount_cents <> p_amount_cents
      or v_movement.reason <> btrim(p_reason)
      or (v_category is null) <> (v_movement.finance_entry_id is null) then
      raise exception 'This save already exists with different details';
    end if;
    if v_category is not null and not exists (
      select 1 from public.finance_entries e
      where e.id = v_movement.finance_entry_id and lower(e.category) = lower(v_category)
    ) then raise exception 'This save already exists with a different category'; end if;
    return v_movement.id;
  end if;

  select id into v_shift from public.cashier_shifts where closed_at is null for update;
  if v_shift is null then raise exception 'Open a shift before recording drawer movements'; end if;
  if v_category is not null then
    select c.name into v_category from public.finance_categories c
    where c.entry_type = case when p_movement_type = 'paid_in' then 'income' else 'expense' end
      and c.is_active and lower(c.name) = lower(v_category);
    if v_category is null then raise exception 'Choose an active category for this entry type'; end if;
    v_entry_id := public.add_finance_entry(
      (now() at time zone 'Asia/Colombo')::date,
      case when p_movement_type = 'paid_in' then 'income' else 'expense' end,
      p_amount_cents, v_category, btrim(p_reason), p_request_id,
      case when p_movement_type = 'paid_out' then 'cash' else 'other' end
    );
  end if;
  insert into public.cash_drawer_movements(
    shift_id, movement_type, amount_cents, reason, created_by,
    finance_entry_id, request_id
  ) values (
    v_shift, p_movement_type, p_amount_cents, btrim(p_reason), auth.uid(),
    v_entry_id, p_request_id
  ) returning * into v_movement;
  return v_movement.id;
end $$;

-- A linked account entry cannot be voided on its own: the physical cash
-- movement would remain, causing the ledger and drawer history to disagree.
create or replace function public.void_finance_entry(p_id uuid)
returns void language plpgsql security invoker set search_path = public as $$
declare v_count integer;
begin
  if exists (select 1 from public.finance_entries
      where id = p_id and supplier_payment_id is not null) then
    raise exception 'Supplier payment expenses are managed from the supplier payment history';
  end if;
  if exists (select 1 from public.cash_drawer_movements
      where finance_entry_id = p_id) then
    raise exception 'Linked cash drawer entries cannot be voided separately';
  end if;
  update public.finance_entries set voided_at = now()
    where id = p_id and voided_at is null and supplier_payment_id is null;
  get diagnostics v_count = row_count;
  if v_count <> 1 then raise exception 'Entry already voided, not found, or access denied'; end if;
end $$;

revoke all on function public.record_cash_drawer_transaction(text,bigint,text,text,uuid) from public;
grant execute on function public.record_cash_drawer_transaction(text,bigint,text,text,uuid)
  to anon, authenticated;
notify pgrst, 'reload schema';
commit;
