-- Run once in SQL Editor before using category icon selection.
-- Existing categories get a generic food icon; choose their icon in Inventory.
begin;
alter table public.categories add column if not exists icon_key text not null default 'food';
comment on column public.categories.icon_key is 'Stable Material icon catalog key selected by the shop; items inherit their category icon.';
notify pgrst, 'reload schema';
commit;
-- Existing INSERT/UPDATE/SELECT grants and RLS policies still apply.
-- No permissions are broadened and no menu names/prices/stock are changed.
