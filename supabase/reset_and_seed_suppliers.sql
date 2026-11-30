-- DESTRUCTIVE SUPPLIER DATA RESET. Run only when preparing a fresh demo.
-- Clears supplier profiles, purchases, payments, returns and linked expenses.
-- Menu items, stock quantities, orders and unrelated accounts data stay intact.
begin;

-- Remove dependent supplier records first. These tables exist after the
-- supplier-return migration used by this project.
delete from public.finance_entries where supplier_payment_id is not null;
update public.item_stock_price_batches set supplier_purchase_item_id = null
  where supplier_purchase_item_id is not null;
update public.stock_adjustments set source_purchase_item_id = null
  where source_purchase_item_id is not null;
delete from public.supplier_return_item_acknowledgements;
delete from public.supplier_return_credit_applications;
delete from public.supplier_return_items;
delete from public.supplier_returns;
delete from public.supplier_payments;
delete from public.supplier_purchase_items;
delete from public.supplier_purchases;
delete from public.suppliers;

insert into public.suppliers
  (id,name,contact_name,phone,email,address,note,is_active) values
 ('a1000000-0000-4000-8000-000000000001','Ceylon Beverages (Pvt) Ltd','Kasun Silva','077 245 6810','orders@ceylonbeverages.lk','No. 18, New Town, Anuradhapura','Soft drinks, water and juices',true),
 ('a1000000-0000-4000-8000-000000000002','Lakmal Food & Grocery Wholesale','S. Lakmal','071 384 9205','sales@lakmalfoods.lk','Dambulla Economic Centre','Rice, eggs, vegetables and dry goods',true),
 ('a1000000-0000-4000-8000-000000000003','PackPro Restaurant Supplies','Iresha Fernando','076 550 1442','orders@packpro.lk','Kurunegala Road, Anuradhapura','Takeaway boxes, bags and napkins',true),
 ('a1000000-0000-4000-8000-000000000004','Highland Dairy Distributors','Nadeesha Perera','075 667 3120','orders@highlanddairy.lk','Mihintale Road, Anuradhapura','Milk, yoghurt and ice cream supplies',true),
 ('a1000000-0000-4000-8000-000000000005','Sampath Meat & Seafood','Chamara Jayasinghe','078 901 5521','sales@sampathmeat.lk','Fish Market Road, Anuradhapura','Fresh chicken, fish and meat',true);

insert into public.supplier_purchases
  (id,supplier_id,supplier_invoice,purchase_date,total_amount,note) values
 ('b1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000001','CB-10482',current_date-8,42000,'Weekly beverages - paid in full'),
 ('b1000000-0000-4000-8000-000000000002','a1000000-0000-4000-8000-000000000002','LF-7781',current_date-5,68500,'Kitchen provisions - part payment made'),
 ('b1000000-0000-4000-8000-000000000003','a1000000-0000-4000-8000-000000000003','PP-0418',current_date-3,24600,'Packaging supplies - due today'),
 ('b1000000-0000-4000-8000-000000000004','a1000000-0000-4000-8000-000000000004','HD-9207',current_date-2,18500,'Dairy delivery - due tomorrow'),
 ('b1000000-0000-4000-8000-000000000005','a1000000-0000-4000-8000-000000000005','SM-3149',current_date,32400,'Fresh delivery received today'),
 ('b1000000-0000-4000-8000-000000000006','a1000000-0000-4000-8000-000000000001','CB-10491',current_date-1,31200,'Today/this week beverage top-up'),
 ('b1000000-0000-4000-8000-000000000007','a1000000-0000-4000-8000-000000000002','LF-7790',current_date-12,15600,'Older grocery invoice - overdue');

insert into public.supplier_purchase_items
  (purchase_id,description,quantity,unit_cost,subtotal) values
 ('b1000000-0000-4000-8000-000000000001','Cola and orange soda cases',12,3500,42000),
 ('b1000000-0000-4000-8000-000000000002','Rice, eggs, oil and vegetables',1,68500,68500),
 ('b1000000-0000-4000-8000-000000000003','Takeaway boxes, bags and napkins',1,24600,24600),
 ('b1000000-0000-4000-8000-000000000004','Milk, yoghurt and ice cream',1,18500,18500),
 ('b1000000-0000-4000-8000-000000000005','Chicken and fish supplies',1,32400,32400),
 ('b1000000-0000-4000-8000-000000000006','Beverage top-up cases',8,3900,31200),
 ('b1000000-0000-4000-8000-000000000007','Dry goods and spices',1,15600,15600);

insert into public.supplier_payments
  (purchase_id,amount,payment_method,payment_date,note) values
 ('b1000000-0000-4000-8000-000000000001',42000,'bank_transfer',current_date-7,'Paid in full by bank transfer'),
 ('b1000000-0000-4000-8000-000000000002',35000,'cash',current_date-3,'Part payment at delivery'),
 ('b1000000-0000-4000-8000-000000000006',10000,'cash',current_date,'Cash advance; balance remains'),
 ('b1000000-0000-4000-8000-000000000007',5000,'bank_transfer',current_date-9,'Part payment against overdue invoice');

insert into public.finance_entries
  (entry_date,entry_type,amount,category,note,supplier_payment_id)
select pay.payment_date,'expense',pay.amount,'Supplier payment',
  concat('Supplier: ',s.name,' · Invoice ',p.supplier_invoice,' · ',pay.note),pay.id
from public.supplier_payments pay join public.supplier_purchases p on p.id=pay.purchase_id
join public.suppliers s on s.id=p.supplier_id;

commit;
