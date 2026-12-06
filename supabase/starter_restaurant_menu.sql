-- Add a broad Sri Lankan restaurant starter menu to an empty or existing menu.
-- Prices below are editable starter estimates in LKR, not verified shop prices.
-- Cooked-to-order foods have NULL stock (untracked); no opening quantities or
-- purchase costs are invented. Existing category/item prices are preserved.
begin;

create temporary table thalarana_starter_menu (
  category text not null,
  name text not null,
  price numeric(10,2) not null
) on commit drop;

insert into thalarana_starter_menu(category, name, price) values
  -- Rice and curry: independent small/large menu items.
  ('Rice & Curry', 'Vegetable Rice & Curry (Small)', 350),
  ('Rice & Curry', 'Vegetable Rice & Curry (Large)', 550),
  ('Rice & Curry', 'Egg Rice & Curry (Small)', 420),
  ('Rice & Curry', 'Egg Rice & Curry (Large)', 650),
  ('Rice & Curry', 'Chicken Rice & Curry (Small)', 580),
  ('Rice & Curry', 'Chicken Rice & Curry (Large)', 850),
  ('Rice & Curry', 'Fish Rice & Curry (Small)', 650),
  ('Rice & Curry', 'Fish Rice & Curry (Large)', 950),
  ('Rice & Curry', 'Beef Rice & Curry (Small)', 750),
  ('Rice & Curry', 'Beef Rice & Curry (Large)', 1100),

  -- Fried rice.
  ('Fried Rice', 'Vegetable Fried Rice (Small)', 400),
  ('Fried Rice', 'Vegetable Fried Rice (Large)', 550),
  ('Fried Rice', 'Egg Fried Rice (Small)', 500),
  ('Fried Rice', 'Egg Fried Rice (Large)', 650),
  ('Fried Rice', 'Chicken Fried Rice (Small)', 650),
  ('Fried Rice', 'Chicken Fried Rice (Large)', 850),
  ('Fried Rice', 'Seafood Fried Rice (Small)', 850),
  ('Fried Rice', 'Seafood Fried Rice (Large)', 1200),
  ('Fried Rice', 'Mixed Fried Rice (Small)', 850),
  ('Fried Rice', 'Mixed Fried Rice (Large)', 1150),

  -- Koththu.
  ('Koththu', 'Vegetable Koththu (Small)', 400),
  ('Koththu', 'Vegetable Koththu (Large)', 550),
  ('Koththu', 'Egg Koththu (Small)', 500),
  ('Koththu', 'Egg Koththu (Large)', 650),
  ('Koththu', 'Chicken Koththu (Small)', 650),
  ('Koththu', 'Chicken Koththu (Large)', 850),
  ('Koththu', 'Cheese Chicken Koththu (Small)', 850),
  ('Koththu', 'Cheese Chicken Koththu (Large)', 1100),
  ('Koththu', 'Dolphin Chicken Koththu (Small)', 900),
  ('Koththu', 'Dolphin Chicken Koththu (Large)', 1200),
  ('Koththu', 'Fish Koththu (Small)', 750),
  ('Koththu', 'Fish Koththu (Large)', 1000),

  -- Noodles.
  ('Noodles', 'Vegetable Noodles (Small)', 400),
  ('Noodles', 'Vegetable Noodles (Large)', 550),
  ('Noodles', 'Egg Noodles (Small)', 500),
  ('Noodles', 'Egg Noodles (Large)', 650),
  ('Noodles', 'Chicken Noodles (Small)', 650),
  ('Noodles', 'Chicken Noodles (Large)', 850),
  ('Noodles', 'Mixed Noodles (Small)', 850),
  ('Noodles', 'Mixed Noodles (Large)', 1150),

  -- Short eats and bakery items, priced per piece.
  ('Short Eats', 'Vegetable Roti', 100),
  ('Short Eats', 'Fish Roll', 120),
  ('Short Eats', 'Chicken Roll', 150),
  ('Short Eats', 'Fish Cutlet', 100),
  ('Short Eats', 'Chicken Cutlet', 120),
  ('Short Eats', 'Vegetable Patty', 120),
  ('Short Eats', 'Chicken Patty', 150),
  ('Short Eats', 'Fish Bun', 150),
  ('Short Eats', 'Chicken Bun', 180),
  ('Short Eats', 'Vegetable Samosa', 100),
  ('Short Eats', 'Egg Roll', 120),
  ('Short Eats', 'Isso Wade', 150),
  ('Short Eats', 'Egg Roti', 180),
  ('Short Eats', 'String Hoppers (10 pcs)', 200),

  -- Desserts.
  ('Desserts', 'Watalappan Cup', 200),
  ('Desserts', 'Caramel Pudding Cup', 180),
  ('Desserts', 'Chocolate Pudding Cup', 220),
  ('Desserts', 'Fruit Salad Cup', 300),
  ('Desserts', 'Ice Cream Cup', 200),

  -- Cold and hot beverages.
  ('Beverages', 'Bottled Water 500ml', 100),
  ('Beverages', 'Bottled Water 1L', 160),
  ('Beverages', 'Cola 400ml', 200),
  ('Beverages', 'Lemon-Lime Soda 400ml', 200),
  ('Beverages', 'Orange Soda 400ml', 200),
  ('Beverages', 'Ginger Beer 400ml', 220),
  ('Beverages', 'Cream Soda 400ml', 200),
  ('Beverages', 'Soda Water 400ml', 180),
  ('Beverages', 'Iced Coffee 250ml', 250),
  ('Beverages', 'Plain Tea', 80),
  ('Beverages', 'Milk Tea', 120),
  ('Beverages', 'Coffee', 150),
  ('Beverages', 'Milo', 220),
  ('Beverages', 'Fresh Lime Juice', 250),
  ('Beverages', 'Mixed Fruit Juice', 300),

  -- Retail items.
  ('Cigarettes', 'Cigarette - Single', 160),

  -- Common sides and add-ons.
  ('Extras & Sides', 'Extra Egg', 150),
  ('Extras & Sides', 'Extra Cheese', 200),
  ('Extras & Sides', 'Extra Chicken', 300),
  ('Extras & Sides', 'Extra Fish', 300),
  ('Extras & Sides', 'Extra Gravy', 100),
  ('Extras & Sides', 'Extra Rice', 200),
  ('Extras & Sides', 'Chilli Paste', 50);

insert into public.categories(name)
select distinct seed.category
from thalarana_starter_menu seed
where not exists (
  select 1 from public.categories category
  where lower(trim(category.name)) = lower(trim(seed.category))
);

insert into public.items(category_id, name, price, stock_quantity, is_available)
select category.id, seed.name, seed.price, null, true
from thalarana_starter_menu seed
join lateral (
  select id from public.categories
  where lower(trim(name)) = lower(trim(seed.category))
  order by id
  limit 1
) category on true
where not exists (
  select 1 from public.items item
  where item.category_id = category.id
    and lower(trim(item.name)) = lower(trim(seed.name))
);

select category.name as category, item.name as item,
       item.price as starter_price_lkr, item.stock_quantity
from public.items item
join public.categories category on category.id = item.category_id
join thalarana_starter_menu seed
  on lower(trim(seed.category)) = lower(trim(category.name))
 and lower(trim(seed.name)) = lower(trim(item.name))
order by category.name, item.name;

commit;
