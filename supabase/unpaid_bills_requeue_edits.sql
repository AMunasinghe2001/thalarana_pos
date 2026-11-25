-- Apply after unpaid_bills_pending_batches.sql.
-- An edited unpaid order needs to be handed over again, even if it was
-- previously marked Issued. The edit and pending reset are one transaction.
begin;
create or replace function public.requeue_edited_unpaid_bill()
returns trigger language plpgsql security invoker set search_path = public as $$
begin
  if jsonb_array_length(new.pending_batches) >
     jsonb_array_length(old.pending_batches) then
    new.issued_at := null;
  end if;
  return new;
end $$;

drop trigger if exists requeue_edited_unpaid_bill on public.unpaid_bills;
create trigger requeue_edited_unpaid_bill
  before update of pending_batches on public.unpaid_bills
  for each row execute function public.requeue_edited_unpaid_bill();
revoke all on function public.requeue_edited_unpaid_bill()
  from public, anon, authenticated;
notify pgrst, 'reload schema';
commit;
