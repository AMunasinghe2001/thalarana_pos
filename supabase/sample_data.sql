-- DEMO menu prices and opening quantities, not live market prices.
-- Run after checkout_order.sql. No orders or revenue are fabricated.
-- Existing names, prices and quantities are preserved. Run as a single script.
begin;
-- Serialize concurrent executions of this seed (not normal app writes).
select pg_advisory_xact_lock(782164309);

create temporary table thalarana_sample_menu (
  category text, name text, price numeric(10,2), stock integer
) on commit drop;

insert into thalarana_sample_menu values
 ('Rice & Curry', 'Vegetable Rice & Curry', 350, null),
 ('Rice & Curry', 'Egg Rice & Curry', 420, null),
 ('Rice & Curry', 'Chicken Rice & Curry', 580, null),
 ('Rice & Curry', 'Fish Rice & Curry', 520, null),
 ('Fried Rice', 'Vegetable Fried Rice', 550, null),
 ('Fried Rice', 'Egg Fried Rice', 650, null),
 ('Fried Rice', 'Chicken Fried Rice', 850, null),
 ('Fried Rice', 'Mixed Fried Rice', 1150, null),
 ('Koththu', 'Vegetable Koththu', 550, null),
 ('Koththu', 'Egg Koththu', 650, null),
 ('Koththu', 'Chicken Koththu', 850, null),
 ('Koththu', 'Cheese Chicken Koththu', 1100, null),
 ('Koththu', 'Dolphin Chicken Koththu', 1200, null),
 ('Short Eats', 'Vegetable Roti', 100, 30),
 ('Short Eats', 'Fish Roll', 120, 24),
 ('Short Eats', 'Chicken Patty', 150, 18),
 ('Beverages', 'Bottled Water 500ml', 100, 48),
 ('Beverages', 'Bottled Water 1L', 160, 24),
 ('Beverages', 'Cola 400ml', 200, 36),
 ('Beverages', 'Ginger Beer 400ml', 220, 24),
 ('Beverages', 'Orange Soda 400ml', 200, 4),
 ('Beverages', 'Lime Soda', 300, null),
 ('Beverages', 'Iced Coffee 250ml', 250, 0),
 ('Desserts', 'Watalappan Cup', 200, 15),
 ('Desserts', 'Caramel Pudding Cup', 180, 3),
 ('Cigarettes', 'Cigarette - Single', 160, 100);

insert into public.categories(name)
select distinct s.category from thalarana_sample_menu s
where not exists (select 1 from public.categories c where lower(c.name) = lower(s.category));

insert into public.items(category_id, name, price, stock_quantity, is_available)
select c.id, s.name, s.price, s.stock, true
from thalarana_sample_menu s
cross join lateral (
  select id from public.categories where lower(name) = lower(s.category) order by id limit 1
) c
where not exists (
  select 1 from public.items i where i.category_id = c.id and lower(i.name) = lower(s.name)
);

-- Preview seeded data. NULL stock is unlimited/untracked; 0 is sold out.
select c.name as category, i.name, i.price, i.stock_quantity
from public.items i join public.categories c on c.id = i.category_id
join thalarana_sample_menu s on lower(s.category) = lower(c.name) and lower(s.name) = lower(i.name)
order by c.name, i.name;
commit;
