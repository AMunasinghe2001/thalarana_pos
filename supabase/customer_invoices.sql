-- Customer credit invoices. Apply after unpaid_bills_order_numbers.sql,
-- unpaid_bills_pending_batches.sql, cash_tender.sql and backend_role_security.sql.
begin;

create table if not exists public.customer_invoices (
  id uuid primary key default gen_random_uuid(),
  invoice_number text not null unique,
  order_number integer not null unique,
  unpaid_bill_id uuid unique references public.unpaid_bills(id) on delete set null,
  order_id uuid references public.orders(id) on delete set null,
  customer_name text not null check (length(btrim(customer_name)) between 1 and 160),
  customer_contact text not null default '' check (length(customer_contact) <= 80),
  due_date date not null,
  invoice_note text not null default '' check (length(invoice_note) <= 500),
  order_type text not null check (order_type in ('takeaway', 'dining', 'party')),
  line_items jsonb not null check (jsonb_typeof(line_items) = 'array'),
  subtotal_amount numeric(10,2) not null check (subtotal_amount >= 0),
  discount_amount numeric(10,2) not null default 0 check (discount_amount >= 0),
  total_amount numeric(10,2) not null check (total_amount >= 0),
  status text not null default 'unpaid' check (status in ('unpaid', 'paid', 'voided')),
  issued_at timestamptz not null default now(),
  paid_at timestamptz,
  payment_method text check (payment_method in ('cash', 'card', 'transfer')),
  created_by uuid references auth.users(id) on delete set null,
  check (subtotal_amount - discount_amount = total_amount),
  check ((status = 'paid') = (paid_at is not null)),
  check ((status = 'paid') = (payment_method is not null))
);

create index if not exists customer_invoices_status_due_idx
  on public.customer_invoices(status, due_date, issued_at desc);
create index if not exists customer_invoices_order_id_idx
  on public.customer_invoices(order_id) where order_id is not null;

alter table public.customer_invoices enable row level security;
revoke all on public.customer_invoices from public, anon;
grant select on public.customer_invoices to authenticated;
drop policy if exists customer_invoices_staff_read on public.customer_invoices;
create policy customer_invoices_staff_read on public.customer_invoices
  for select to authenticated using (private.is_staff());

create or replace function public.sync_customer_invoice_from_unpaid_bill()
returns trigger language plpgsql security definer
set search_path = public, private, pg_temp as $$
begin
  if not private.is_staff() then raise exception 'Staff account required'; end if;
  update public.customer_invoices
  set line_items = new.display_items,
      subtotal_amount = new.total_amount + new.discount_amount,
      discount_amount = new.discount_amount,
      total_amount = new.total_amount,
      order_type = new.order_type
  where unpaid_bill_id = new.id and status = 'unpaid';
  return new;
end;
$$;
drop trigger if exists sync_customer_invoice_from_unpaid_bill
  on public.unpaid_bills;
create trigger sync_customer_invoice_from_unpaid_bill
  after update of display_items, discount_amount, total_amount, order_type
  on public.unpaid_bills for each row
  execute function public.sync_customer_invoice_from_unpaid_bill();
revoke all on function public.sync_customer_invoice_from_unpaid_bill()
  from public, anon, authenticated;

create or replace function public.create_customer_invoice(
  p_bill_id uuid,
  p_order_type text,
  p_items jsonb,
  p_display_items jsonb,
  p_pending_batches jsonb,
  p_discount_amount numeric,
  p_total_amount numeric,
  p_customer_name text,
  p_customer_contact text,
  p_due_date date,
  p_invoice_note text default ''
) returns jsonb language plpgsql security definer set search_path = public, private, auth, pg_temp as $$
declare
  v_order_number integer;
  v_invoice_number text;
  v_subtotal numeric(10,2);
  v_contact text := btrim(coalesce(p_customer_contact, ''));
  v_note text := btrim(coalesce(p_invoice_note, ''));
begin
  if not private.is_staff() then raise exception 'Staff account required'; end if;
  if p_bill_id is null or p_order_type not in ('takeaway','dining','party')
     or p_items is null or jsonb_typeof(p_items) <> 'array'
     or jsonb_array_length(p_items) = 0
     or p_display_items is null or jsonb_typeof(p_display_items) <> 'array'
     or p_pending_batches is null or jsonb_typeof(p_pending_batches) <> 'array'
     or p_discount_amount is null or p_discount_amount < 0
     or p_total_amount is null or p_total_amount < 0
     or length(btrim(coalesce(p_customer_name,''))) not between 1 and 160
     or length(v_contact) > 80 or length(v_note) > 500
     or p_due_date is null then
    raise exception 'Enter valid customer, due date and invoice details';
  end if;
  v_subtotal := p_total_amount + p_discount_amount;

  insert into public.unpaid_bills(
    id, order_type, items, display_items, discount_amount, total_amount,
    pending_batches
  ) values (
    p_bill_id, p_order_type, p_items, p_display_items, p_discount_amount,
    p_total_amount, p_pending_batches
  ) returning order_number into v_order_number;

  v_invoice_number := 'INV-' ||
    to_char(timezone('Asia/Colombo', now()), 'YYYY') || '-' ||
    lpad(v_order_number::text, 4, '0');

  insert into public.customer_invoices(
    invoice_number, order_number, unpaid_bill_id, customer_name,
    customer_contact, due_date, invoice_note, order_type, line_items,
    subtotal_amount, discount_amount, total_amount, created_by
  ) values (
    v_invoice_number, v_order_number, p_bill_id,
    btrim(p_customer_name), v_contact, p_due_date, v_note, p_order_type,
    p_display_items, v_subtotal, p_discount_amount, p_total_amount, auth.uid()
  );

  return jsonb_build_object(
    'invoice_number', v_invoice_number,
    'order_number', v_order_number,
    'invoice_id', (select id from public.customer_invoices
      where invoice_number = v_invoice_number)
  );
end;
$$;
revoke all on function public.create_customer_invoice(
  uuid,text,jsonb,jsonb,jsonb,numeric,numeric,text,text,date,text
) from public, anon;
grant execute on function public.create_customer_invoice(
  uuid,text,jsonb,jsonb,jsonb,numeric,numeric,text,text,date,text
) to authenticated;

create or replace function public.settle_customer_invoice(
  p_invoice_number text,
  p_payment_method text,
  p_cash_received_cents bigint default null
) returns integer language plpgsql security definer set search_path = public, private, auth, pg_temp as $$
declare
  v_invoice public.customer_invoices%rowtype;
  v_bill public.unpaid_bills%rowtype;
  v_generated_number integer;
  v_order_id uuid;
begin
  if not private.is_staff() then raise exception 'Staff account required'; end if;
  select * into v_invoice from public.customer_invoices
  where invoice_number = btrim(coalesce(p_invoice_number,''))
  for update;
  if not found or v_invoice.status <> 'unpaid'
     or v_invoice.unpaid_bill_id is null then
    raise exception 'Invoice is already paid or unavailable';
  end if;
  select * into v_bill from public.unpaid_bills
  where id = v_invoice.unpaid_bill_id for update;
  if not found then raise exception 'Invoice bill is unavailable'; end if;

  if p_payment_method = 'cash' then
    v_generated_number := public.checkout_order_with_cash(
      v_bill.id, p_payment_method, v_bill.items, v_bill.order_type,
      v_bill.discount_amount, p_cash_received_cents
    );
  elsif p_payment_method in ('card','transfer')
        and p_cash_received_cents is null then
    v_generated_number := public.checkout_order(
      v_bill.id, p_payment_method, v_bill.items, v_bill.order_type,
      v_bill.discount_amount
    );
  else
    raise exception 'Invalid invoice payment details';
  end if;

  update public.orders set order_number = v_bill.order_number
  where client_order_id = v_bill.id and order_number = v_generated_number
  returning id into v_order_id;
  if v_order_id is null then
    raise exception 'Invoice payment could not be confirmed';
  end if;

  update public.customer_invoices set
    status = 'paid', paid_at = now(), payment_method = p_payment_method,
    order_id = v_order_id, unpaid_bill_id = null
  where id = v_invoice.id and status = 'unpaid';
  if not found then raise exception 'Invoice status could not be updated'; end if;

  delete from public.unpaid_bills where id = v_bill.id;
  return v_invoice.order_number;
end;
$$;
revoke all on function public.settle_customer_invoice(text,text,bigint)
  from public, anon;
grant execute on function public.settle_customer_invoice(text,text,bigint)
  to authenticated;

notify pgrst, 'reload schema';
commit;
