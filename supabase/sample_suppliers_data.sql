-- DEMO ONLY: suppliers, itemized invoices and payments for previewing the
-- Suppliers page. It mirrors demo payments into linked expenses; it does not
-- create or change menu items, stock, or sales.
-- Apply after suppliers.sql. Safe to rerun: fixed IDs are inserted once and
-- existing demo entries are left untouched.
begin;

insert into public.suppliers
  (id, name, contact_name, phone, email, address, note, is_active)
values
  ('10000000-0000-4000-8000-000000000001', 'Freshway Beverage Distributors',
   'Nimal Perera', '077 245 6810', 'orders@freshway.example',
   'No. 18, New Town, Anuradhapura', 'Bottled water and soft drinks', true),
  ('10000000-0000-4000-8000-000000000002', 'Lakmal Food & Grocery Wholesale',
   'S. Lakmal', '071 384 9205', 'sales@lakmal-wholesale.example',
   'Dambulla Economic Centre', 'Rice, eggs, vegetables and dry goods', true),
  ('10000000-0000-4000-8000-000000000003', 'PackPro Restaurant Supplies',
   'Iresha Fernando', '076 550 1442', 'hello@packpro.example',
   'Kurunegala Road, Anuradhapura', 'Takeaway boxes, bags and napkins', true)
on conflict (id) do nothing;

insert into public.supplier_purchases
  (id, supplier_id, supplier_invoice, purchase_date, total_amount, note)
values
  ('20000000-0000-4000-8000-000000000001',
   '10000000-0000-4000-8000-000000000001', 'FW-INV-2084', current_date - 1,
   84000.00, 'Weekly beverage delivery'),
  ('20000000-0000-4000-8000-000000000002',
   '10000000-0000-4000-8000-000000000002', 'LF-INV-7716', current_date - 2,
   75500.00, 'Rice, eggs and kitchen provisions'),
  ('20000000-0000-4000-8000-000000000003',
   '10000000-0000-4000-8000-000000000003', 'PP-INV-0391', current_date - 4,
   48000.00, 'Monthly takeaway packaging order')
on conflict (id) do nothing;

insert into public.supplier_purchase_items
  (id, purchase_id, description, quantity, unit_cost, subtotal)
values
  ('40000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'Cola 400ml bottles · cases', 10, 3800.00, 38000.00),
  ('40000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000001', 'Orange soda 400ml · cases', 8, 3500.00, 28000.00),
  ('40000000-0000-4000-8000-000000000003', '20000000-0000-4000-8000-000000000001', 'Bottled water · cases', 10, 1800.00, 18000.00),
  ('40000000-0000-4000-8000-000000000004', '20000000-0000-4000-8000-000000000002', 'Samba rice · kg', 50, 350.00, 17500.00),
  ('40000000-0000-4000-8000-000000000005', '20000000-0000-4000-8000-000000000002', 'Cooking oil · litres', 20, 900.00, 18000.00),
  ('40000000-0000-4000-8000-000000000006', '20000000-0000-4000-8000-000000000002', 'Egg trays', 10, 1800.00, 18000.00),
  ('40000000-0000-4000-8000-000000000007', '20000000-0000-4000-8000-000000000002', 'Mixed vegetables · kg', 30, 450.00, 13500.00),
  ('40000000-0000-4000-8000-000000000008', '20000000-0000-4000-8000-000000000002', 'Spices and condiments · lot', 1, 8500.00, 8500.00),
  ('40000000-0000-4000-8000-000000000009', '20000000-0000-4000-8000-000000000003', 'Takeaway lunch boxes · packs', 20, 1200.00, 24000.00),
  ('40000000-0000-4000-8000-000000000010', '20000000-0000-4000-8000-000000000003', 'Paper takeaway bags · packs', 20, 800.00, 16000.00),
  ('40000000-0000-4000-8000-000000000011', '20000000-0000-4000-8000-000000000003', 'Napkins · packs', 10, 800.00, 8000.00)
on conflict (id) do nothing;

insert into public.supplier_payments
  (id, purchase_id, amount, payment_method, payment_date, note)
values
  ('30000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 50000.00, 'bank_transfer', current_date, 'Advance paid by bank transfer'),
  ('30000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002', 50000.00, 'cash', current_date - 1, 'Part payment at delivery'),
  ('30000000-0000-4000-8000-000000000003', '20000000-0000-4000-8000-000000000002', 10000.00, 'bank_transfer', current_date, 'Second part payment'),
  ('30000000-0000-4000-8000-000000000004', '20000000-0000-4000-8000-000000000003', 48000.00, 'cash', current_date - 3, 'Paid in full')
on conflict (id) do nothing;

-- Mirror demo supplier payments into the expense ledger, matching the live
-- record_supplier_payment transaction. The link makes reruns idempotent.
insert into public.finance_entries
  (entry_date, entry_type, amount, category, note, supplier_payment_id)
select pay.payment_date, 'expense', pay.amount, 'Supplier payment',
  concat_ws(' · ', 'Supplier: ' || s.name,
    nullif('Invoice ' || nullif(p.supplier_invoice, ''), 'Invoice '),
    nullif(pay.note, '')),
  pay.id
from public.supplier_payments pay
join public.supplier_purchases p on p.id = pay.purchase_id
join public.suppliers s on s.id = p.supplier_id
where pay.id in (
  '30000000-0000-4000-8000-000000000001',
  '30000000-0000-4000-8000-000000000002',
  '30000000-0000-4000-8000-000000000003',
  '30000000-0000-4000-8000-000000000004'
)
on conflict (supplier_payment_id) where supplier_payment_id is not null do nothing;

commit;

-- Expected demo balances: Freshway Rs. 34,000; Lakmal Rs. 15,500;
-- PackPro Rs. 0. These are illustrative values, not current supplier quotes.
