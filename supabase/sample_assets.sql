-- Optional, clearly marked demo records for the Admin > Assets page.
-- Apply asset_purchase_expenses.sql first. No payments are seeded, so this
-- sample does not create fabricated expense/report entries.
begin;

insert into public.assets(
  name, category, quantity, purchase_cost, paid_amount, purchase_date,
  status, asset_code, notes
)
select sample.name, sample.category, sample.quantity, sample.purchase_cost,
  0, sample.purchase_date, sample.status, sample.asset_code, sample.notes
from (values
  ('Commercial Gas Stove 2-Burner', 'Appliances', 1, 48500.00::numeric, date '2025-02-14', 'active', 'DEMO-AST-001', 'DEMO SAMPLE - replace with actual purchase and payment details.'),
  ('Rice Cooker 10L', 'Appliances', 2, 36000.00::numeric, date '2025-03-08', 'active', 'DEMO-AST-002', 'DEMO SAMPLE - replace with actual purchase and payment details.'),
  ('Upright Display Chiller', 'Appliances', 1, 189000.00::numeric, date '2025-04-20', 'active', 'DEMO-AST-003', 'DEMO SAMPLE - replace with actual purchase and payment details.'),
  ('Chest Freezer 300L', 'Appliances', 1, 145000.00::numeric, date '2025-05-11', 'under_repair', 'DEMO-AST-004', 'DEMO SAMPLE - replace with actual purchase and payment details.'),
  ('Stainless Steel Pot 20L', 'Kitchenware', 4, 32000.00::numeric, date '2025-06-02', 'active', 'DEMO-AST-005', 'DEMO SAMPLE - replace with actual purchase and payment details.'),
  ('Dining Table 4-Seater', 'Furniture', 6, 132000.00::numeric, date '2025-07-15', 'active', 'DEMO-AST-006', 'DEMO SAMPLE - replace with actual purchase and payment details.'),
  ('Dining Chair', 'Furniture', 24, 96000.00::numeric, date '2025-07-15', 'active', 'DEMO-AST-007', 'DEMO SAMPLE - replace with actual purchase and payment details.'),
  ('Thermal Receipt Printer', 'POS & Electronics', 2, 44000.00::numeric, date '2025-08-03', 'active', 'DEMO-AST-008', 'DEMO SAMPLE - replace with actual purchase and payment details.')
) as sample(name, category, quantity, purchase_cost, purchase_date, status, asset_code, notes)
where not exists (
  select 1 from public.assets existing
  where lower(existing.asset_code) = lower(sample.asset_code)
);

commit;
