-- Apply after checkout_order.sql, order_history.sql, correct_issued_order.sql,
-- and stock_adjustments.sql. This migration is local until run in Supabase.
begin;

-- Attribute future stock adjustments and corrections to the signed-in staff
-- account; existing rows remain intact with a null actor.
alter table public.order_corrections
  add column if not exists corrected_by uuid default auth.uid();
alter table public.stock_adjustments
  add column if not exists adjusted_by uuid default auth.uid();

create table if not exists public.order_voids (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders(id) on delete restrict,
  receipt_snapshot jsonb not null,
  reason text not null check (length(trim(reason)) between 3 and 240),
  tracked_stock_restocked boolean not null default false,
  restocked_stock jsonb not null default '[]'::jsonb,
  voided_by uuid default auth.uid(),
  voided_at timestamptz not null default now()
);
alter table public.order_voids add column if not exists
  restocked_stock jsonb not null default '[]'::jsonb;
alter table public.order_voids enable row level security;
drop policy if exists order_voids_read_staff on public.order_voids;
create policy order_voids_read_staff on public.order_voids
  for select to authenticated using (true);
drop policy if exists order_voids_insert_staff on public.order_voids;
create policy order_voids_insert_staff on public.order_voids
  for insert to authenticated with check (true);
grant select, insert on public.order_voids to authenticated;

create table if not exists public.item_price_changes (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.items(id) on delete restrict,
  item_name text not null,
  old_price numeric(10,2) not null,
  new_price numeric(10,2) not null,
  changed_by uuid default auth.uid(),
  changed_at timestamptz not null default now()
);
create index if not exists item_price_changes_created_idx
  on public.item_price_changes(changed_at desc, id desc);
alter table public.item_price_changes enable row level security;
drop policy if exists item_price_changes_read_staff on public.item_price_changes;
create policy item_price_changes_read_staff on public.item_price_changes
  for select to authenticated using (true);
grant select on public.item_price_changes to authenticated;

create or replace function public.audit_item_price_change()
returns trigger language plpgsql security definer set search_path=public,auth as $$
begin
  if new.price is distinct from old.price then
    insert into public.item_price_changes(item_id,item_name,old_price,new_price,changed_by)
      values (new.id,new.name,old.price,new.price,auth.uid());
  end if;
  return new;
end $$;
revoke all on function public.audit_item_price_change() from public, anon, authenticated;
drop trigger if exists audit_item_price_change on public.items;
create trigger audit_item_price_change after update of price on public.items
  for each row execute function public.audit_item_price_change();

create or replace function public.void_issued_order(
  p_order_id uuid,
  p_reason text,
  p_restock_tracked_stock boolean default false
) returns integer language plpgsql security invoker set search_path=public as $$
declare
  v_order public.orders%rowtype;
  v_line record;
  v_count integer;
  v_stock integer;
  v_item_name text;
  v_restocked jsonb := '[]'::jsonb;
begin
  if p_order_id is null or length(trim(coalesce(p_reason,''))) not between 3 and 240 then
    raise exception 'Enter a cancellation reason between 3 and 240 characters';
  end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.status <> 'completed' then
    raise exception 'Completed bill not found, already voided, or access denied';
  end if;

  -- Lock tracked stock in stable order and restore only when staff confirm that
  -- sealed/unused goods can safely return to sale. Food is never auto-restocked.
  if p_restock_tracked_stock then
    for v_line in
      select i.id, sum(oi.quantity)::bigint as quantity
      from public.order_items oi join public.items i on i.id=oi.item_id
      where oi.order_id=p_order_id and i.stock_quantity is not null
      group by i.id order by i.id
    loop
      select stock_quantity,name into v_stock,v_item_name
        from public.items where id=v_line.id and stock_quantity is not null for update;
      if not found then raise exception 'Tracked item disappeared during void'; end if;
      if v_stock::bigint + v_line.quantity > 2147483647 then
        raise exception 'Restocking % would exceed the supported stock limit',v_item_name;
      end if;
      update public.items set stock_quantity=v_stock+v_line.quantity
        where id=v_line.id and stock_quantity is not null;
      get diagnostics v_count=row_count;
      if v_count <> 1 then raise exception 'Tracked stock could not be restored'; end if;
      v_restocked:=v_restocked||jsonb_build_array(jsonb_build_object(
        'item_id',v_line.id,'item_name',v_item_name,'quantity',v_line.quantity,
        'stock_before',v_stock,'stock_after',v_stock+v_line.quantity));
    end loop;
  end if;

  insert into public.order_voids(order_id,receipt_snapshot,reason,tracked_stock_restocked,restocked_stock)
    values (p_order_id,public.get_order_receipt(p_order_id,null),trim(p_reason),
      jsonb_array_length(v_restocked)>0,v_restocked);
  update public.orders set status='voided' where id=p_order_id and status='completed';
  get diagnostics v_count=row_count;
  if v_count <> 1 then raise exception 'Bill could not be voided'; end if;
  return v_order.order_number;
end $$;
revoke all on function public.void_issued_order(uuid,text,boolean) from public, anon;
grant execute on function public.void_issued_order(uuid,text,boolean) to authenticated;

create or replace function public.get_business_audit_log(
  p_search text default '', p_limit integer default 100
) returns table(
  id uuid, event_type text, event_at timestamptz, title text,
  details jsonb, actor_id uuid
) language sql stable security invoker set search_path=public as $$
  with events as (
    select v.id, 'bill_voided'::text as event_type, v.voided_at as event_at,
      'Bill #' || coalesce(v.receipt_snapshot->>'order_number','?') || ' voided' as title,
      jsonb_build_object('reason',v.reason,'total_cents',v.receipt_snapshot->'total_cents',
        'tracked_stock_restocked',v.tracked_stock_restocked,
        'restocked_stock',v.restocked_stock,
        'receipt',v.receipt_snapshot) as details, v.voided_by as actor_id
      from public.order_voids v
    union all
    select p.id, 'price_changed', p.changed_at,
      p.item_name || ' price changed',
      jsonb_build_object('old_price',p.old_price,'new_price',p.new_price),p.changed_by
      from public.item_price_changes p
    union all
    select s.id, 'stock_adjusted', s.created_at,
      s.item_name || case when s.reason = 'supplier_purchase'
        then ' stock received' else ' stock adjusted' end,
      jsonb_build_object('reason',s.reason,'note',s.note,'quantity',s.quantity,
        'stock_before',s.stock_before,'stock_after',s.stock_after),s.adjusted_by
      from public.stock_adjustments s
    union all
    select c.id, 'bill_corrected', c.corrected_at,
      'Bill #' || coalesce(c.previous_receipt->>'order_number','?') || ' corrected',
      jsonb_build_object('previous_receipt',c.previous_receipt),c.corrected_by
      from public.order_corrections c
  )
  select e.id,e.event_type,e.event_at,e.title,e.details,e.actor_id
  from events e
  where coalesce(trim(p_search),'')='' or e.title ilike '%'||trim(p_search)||'%'
    or e.event_type ilike '%'||trim(p_search)||'%'
    or coalesce(e.details->>'reason','') ilike '%'||trim(p_search)||'%'
    or coalesce(e.details->>'note','') ilike '%'||trim(p_search)||'%'
  order by e.event_at desc,e.id desc
  limit greatest(1,least(coalesce(p_limit,100),500));
$$;
grant execute on function public.get_business_audit_log(text,integer) to authenticated;

notify pgrst,'reload schema';
commit;
