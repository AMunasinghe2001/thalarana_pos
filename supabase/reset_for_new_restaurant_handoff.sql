-- Destructively prepare a clean client handoff database.
-- Run manually in the Supabase SQL Editor after reviewing the target list.
-- Removes app data and Auth users while preserving schemas, functions,
-- policies, triggers, and the first-admin bootstrap function. Sequences are
-- intentionally not restarted because Supabase-owned Auth sequences cannot
-- be reset by the SQL Editor role.
-- The first verified account created after this reset becomes Admin; Admin
-- access is then protected separately by the existing Admin PIN flow.

begin;

do $reset_for_handoff$
declare
  v_tables text;
begin
  select string_agg(format('%I.%I', n.nspname, c.relname), ', ' order by n.nspname, c.relname)
    into v_tables
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where (
      n.nspname in ('public', 'private')
      or (n.nspname = 'auth' and c.relname = 'users')
    )
    and c.relkind in ('r', 'p')
    and not c.relispartition;

  if v_tables is null then
    raise notice 'No application/Auth user tables found.';
    return;
  end if;

  raise notice 'Truncating handoff data tables: %', v_tables;
  execute 'truncate table ' || v_tables || ' cascade';
end
$reset_for_handoff$;

commit;
