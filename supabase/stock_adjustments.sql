-- Apply after checkout_order.sql and inventory.sql.
-- SECURITY INVOKER: callers need UPDATE(stock_quantity) on tracked items and
-- SELECT/INSERT access to stock_adjustments through their normal RLS policies.
begin;

create table if not exists public.stock_adjustments (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.items(id) on delete restrict,
  quantity integer not null check (quantity > 0),
  reason text not null check (reason in (
    'damaged', 'expired', 'lost', 'other', 'supplier_return',
    'supplier_purchase'
  )),
  note text not null default '',
  stock_before integer not null check (stock_before >= 0),
  stock_after integer not null check (stock_after >= 0),
  created_at timestamptz not null default now(),
  check (
    (reason = 'supplier_purchase' and stock_before + quantity = stock_after)
    or
    (reason <> 'supplier_purchase' and stock_before - quantity = stock_after)
  )
);

-- Older databases only allowed stock decreases. Supplier receipts are stock
-- increases, so upgrade both checks without weakening the loss/return rules.
alter table public.stock_adjustments
  drop constraint if exists stock_adjustments_reason_check;
alter table public.stock_adjustments
  add constraint stock_adjustments_reason_check check (reason in (
    'damaged', 'expired', 'lost', 'other', 'supplier_return',
    'supplier_purchase'
  ));
alter table public.stock_adjustments
  drop constraint if exists stock_adjustments_check;
alter table public.stock_adjustments
  drop constraint if exists stock_adjustments_movement_check;
alter table public.stock_adjustments
  add constraint stock_adjustments_movement_check check (
    (reason = 'supplier_purchase' and stock_before + quantity = stock_after)
    or
    (reason <> 'supplier_purchase' and stock_before - quantity = stock_after)
  );

create index if not exists stock_adjustments_item_created_idx
  on public.stock_adjustments(item_id, created_at desc);
alter table public.stock_adjustments add column if not exists item_name text;
update public.stock_adjustments as adjustment
  set item_name = item.name
  from public.items as item
  where adjustment.item_id = item.id and adjustment.item_name is null;
alter table public.stock_adjustments alter column item_name set not null;
alter table public.stock_adjustments enable row level security;

create or replace function public.adjust_item_stock(
  p_item_id uuid,
  p_quantity integer,
  p_reason text,
  p_note text default ''
) returns integer
language plpgsql security invoker set search_path = public as $$
declare
  v_stock integer;
  v_after integer;
  v_updated integer;
  v_item_name text;
begin
  if p_item_id is null or p_quantity is null or p_quantity <= 0 then
    raise exception 'Select a tracked item and enter a positive adjustment quantity';
  end if;
  if p_reason not in ('damaged', 'expired', 'lost', 'other') or p_reason is null then
    raise exception 'Choose a valid stock adjustment reason';
  end if;
  if length(coalesce(p_note, '')) > 240 then
    raise exception 'Adjustment note must be 240 characters or fewer';
  end if;

  select stock_quantity, name into v_stock, v_item_name
    from public.items where id = p_item_id for update;
  if not found then raise exception 'Item not found or stock access denied'; end if;
  if v_stock is null then
    raise exception 'Stock is not tracked for this item';
  end if;
  if p_quantity > v_stock then
    raise exception 'Insufficient stock: only % units are available', v_stock;
  end if;

  v_after := v_stock - p_quantity;
  update public.items set stock_quantity = v_after
    where id = p_item_id and stock_quantity = v_stock and stock_quantity is not null;
  get diagnostics v_updated = row_count;
  if v_updated <> 1 then raise exception 'Stock update denied'; end if;

  insert into public.stock_adjustments
    (item_id, item_name, quantity, reason, note, stock_before, stock_after)
  values (p_item_id, v_item_name, p_quantity, p_reason,
    coalesce(trim(p_note), ''), v_stock, v_after);
  return v_after;
end;
$$;

create or replace function public.get_stock_adjustment_history(
  p_item_id uuid,
  p_limit integer default 8
) returns table(
  id uuid, quantity integer, reason text, note text,
  stock_before integer, stock_after integer, created_at timestamptz
)
language sql stable security invoker set search_path = public as $$
  select adjustment.id, adjustment.quantity, adjustment.reason, adjustment.note,
    adjustment.stock_before, adjustment.stock_after, adjustment.created_at
  from public.stock_adjustments as adjustment
  where adjustment.item_id = p_item_id
  order by adjustment.created_at desc, adjustment.id desc
  limit greatest(1, least(coalesce(p_limit, 8), 50));
$$;

grant execute on function public.adjust_item_stock(uuid,integer,text,text)
  to anon, authenticated;
grant execute on function public.get_stock_adjustment_history(uuid,integer)
  to anon, authenticated;

create or replace function public.list_stock_adjustments(
  p_search text default '',
  p_limit integer default 50,
  p_offset integer default 0
) returns table(
  id uuid, item_id uuid, item_name text, quantity integer, reason text,
  note text, stock_before integer, stock_after integer, created_at timestamptz
)
language sql stable security invoker set search_path = public as $$
  select adjustment.id, adjustment.item_id, adjustment.item_name,
    adjustment.quantity, adjustment.reason, adjustment.note,
    adjustment.stock_before, adjustment.stock_after, adjustment.created_at
  from public.stock_adjustments as adjustment
  where coalesce(p_search, '') = ''
    or adjustment.item_name ilike '%' || trim(p_search) || '%'
    or adjustment.reason ilike '%' || trim(p_search) || '%'
    or adjustment.note ilike '%' || trim(p_search) || '%'
  order by adjustment.created_at desc, adjustment.id desc
  limit greatest(1, least(coalesce(p_limit, 50), 100))
  offset greatest(0, coalesce(p_offset, 0));
$$;
grant execute on function public.list_stock_adjustments(text,integer,integer)
  to anon, authenticated;

notify pgrst, 'reload schema';
commit;
