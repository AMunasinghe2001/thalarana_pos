-- DEVELOPMENT ONLY while the app bypasses Supabase Auth and uses anon.
-- The client-side Admin PIN is not database authorization.
begin;
grant select, insert, update on public.item_modifiers to anon;
grant insert, delete on public.order_items to anon;
drop policy if exists item_modifiers_anon_dev on public.item_modifiers;
create policy item_modifiers_anon_dev on public.item_modifiers
  for all to anon using (true) with check (true);
commit;
-- Before production, remove this policy and anonymous grants and use staff-auth
-- policies for item_modifiers plus checkout/correction RPCs.
