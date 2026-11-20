-- Optional starter categories for a rice & koththu shop. Safe to rerun.
insert into public.finance_categories(entry_type, name) values
  ('income', 'Delivery income'),
  ('income', 'Catering / party income'),
  ('income', 'Other income'),
  ('expense', 'Stock purchases'),
  ('expense', 'Rent'),
  ('expense', 'Staff salaries'),
  ('expense', 'Gas'),
  ('expense', 'Electricity'),
  ('expense', 'Water'),
  ('expense', 'Transport / delivery'),
  ('expense', 'Packaging'),
  ('expense', 'Repairs & maintenance'),
  ('expense', 'Other expense')
on conflict (entry_type, (lower(name))) do update set is_active = true;
