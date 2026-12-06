-- Apply after assets.sql. Stores category icon selections using a constrained
-- key that maps to the app's built-in Material icon catalog.
begin;

alter table public.asset_categories
  add column if not exists icon_key text not null default 'category';

update public.asset_categories
set icon_key = case lower(btrim(name))
  when 'kitchenware' then 'kitchenware'
  when 'appliances' then 'appliances'
  when 'furniture' then 'furniture'
  when 'pos & electronics' then 'pos'
  else 'category'
end
where icon_key = 'category';

alter table public.asset_categories
  drop constraint if exists asset_categories_icon_key_check;
alter table public.asset_categories
  add constraint asset_categories_icon_key_check
  check (icon_key in (
    'category', 'kitchenware', 'appliances', 'fridge', 'cookware',
    'furniture', 'table', 'pos', 'printer', 'tools', 'cleaning', 'storage'
  ));

notify pgrst, 'reload schema';
commit;
