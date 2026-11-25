-- Apply after unpaid_bills_pending.sql and unpaid_bills_edit.sql.
-- Pending instructions are kept in chronological batches and cleared when
-- the customer receives them. Existing open orders start with one snapshot.
begin;
alter table public.unpaid_bills
  add column if not exists pending_batches jsonb not null default '[]'::jsonb;
alter table public.unpaid_bills
  drop constraint if exists unpaid_bills_pending_batches_array;
alter table public.unpaid_bills
  add constraint unpaid_bills_pending_batches_array
  check (jsonb_typeof(pending_batches) = 'array');
update public.unpaid_bills b set pending_batches = jsonb_build_array(
  jsonb_build_object('at', b.created_at, 'source', 'original', 'changes',
    (select coalesce(jsonb_agg(jsonb_build_object(
      'kind', 'add', 'name', line->>'name',
      'quantity', (line->>'quantity')::integer,
      'modifiers', coalesce(line->'modifiers', '[]'::jsonb)
    ) order by position), '[]'::jsonb)
    from jsonb_array_elements(b.display_items) with ordinality as items(line, position)))
) where b.issued_at is null and b.pending_batches = '[]'::jsonb;
grant update (pending_batches) on public.unpaid_bills to anon, authenticated;
notify pgrst, 'reload schema';
commit;
