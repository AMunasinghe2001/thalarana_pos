-- Destructively clear application records while keeping Supabase Auth users.
-- Run manually in the Supabase SQL Editor after reviewing the target schemas.
-- This preserves schema objects, functions, policies, and auth.users rows.
-- It clears application records in public/private while preserving the staff
-- role assignments and Admin PIN hash needed for the existing shared login flow.
-- Other private rows (including temporary PIN sessions) are cleared.

begin;

do $clear_app_data$
declare
  v_tables text;
begin
  select string_agg(format('%I.%I', n.nspname, c.relname), ', ' order by n.nspname, c.relname)
    into v_tables
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname in ('public', 'private')
    and c.relkind in ('r', 'p')
    and not c.relispartition
    and not (n.nspname = 'private' and c.relname in ('staff_roles', 'admin_pin_secrets'));

  if v_tables is null then
    raise notice 'No application tables found in public/private schemas.';
    return;
  end if;

  raise notice 'Truncating application tables: %', v_tables;
  execute 'truncate table ' || v_tables || ' restart identity cascade';
end
$clear_app_data$;

commit;
