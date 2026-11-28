# Thalarana POS

The supplied restaurant logo is bundled at `assets/branding/thalarana_logo.jpg`.
`RestaurantLogo` presents the original artwork in a circular viewport in the POS
toolbar, Admin workspace, PIN dialog and authentication header. Restart the app
after adding or replacing this asset; no network image service is required.

Android tablet point-of-sale app for a Rice & Koththu restaurant.

## Cash received and change on receipts

For this version, apply `supabase/cash_tender.sql` in Supabase SQL Editor
**after** `offline_order_sync.sql`, `order_history.sql`, and
`correct_issued_order.sql`. If the app still bypasses sign-in for testing,
apply `supabase/cash_tender_access_development.sql` afterward. This second
script grants anonymous update/correction access and is only suitable for the
development database. The existing checkout and correction access migrations
must also be applied. These SQL files are local migrations; Flutter cannot
install them on the remote database by itself.

At cash checkout, the cashier enters the amount handed over. The bill shows
the total and calculated change before saving. The saved order stores the cash
received in cents, and a receipt or later reprint shows **Thalarana Restaurant**,
the amount received, and the change. Card and bank transfer bills do not ask for
cash. Old cash receipts have no recorded tender, so their reprints omit those
two rows. A corrected cash bill asks for the tender again and retains the same
receipt number. Reprints read the stored value; they do not ask the cashier to
retype it. Physical printer output still needs validation on the shop printer.

## Checkout blocked before printing (existing Supabase projects)

For `42501: permission denied for function correct_issued_order` when saving
an **existing** bill, run the entire
`supabase/correct_issued_order_development.sql` file in Supabase SQL Editor.
Run it **after** `supabase/correct_issued_order.sql`: the function migration
revokes anonymous execution, while this development script restores it for the
current login-bypassed app. SQL Editor must report success before retrying the
correction. A denied RPC does not update the bill or reach the printer. These
anonymous permissions are for testing only; use authenticated staff access
before real shop deployment.

For `42501: new row violates row-level security policy for table "orders"`,
apply `supabase/checkout_access_development.sql` in Supabase SQL Editor after
`item_modifiers.sql` and `offline_order_sync.sql`. The current POS opens without
sign-in, so checkout needs development access to insert orders and lines and
return receipt numbers. Apply this file only to the test backend: its policies
allow public-key callers to create sales. A live staff deployment needs
authenticated staff access. This script leaves RLS enabled.

If checkout shows `Item not found or access denied` while the item is visible
in the menu, run the complete `supabase/fix_untracked_item_checkout.sql` file
in Supabase Dashboard > SQL Editor. This updates the installed checkout RPC
so food without stock tracking does not require a stock UPDATE permission.
It also updates the installed order-correction RPC, if present. The script is
transactional and does not change any menu, stock, order or policy records.
Check that SQL Editor reports success before restarting the app and refreshing
the menu. This migration is for an existing installation; fresh installs use
the corrected `offline_order_sync.sql` and `correct_issued_order.sql`.

If checkout shows `Insufficient stock for ...: 100 remaining` when selling only
one unit, the installed checkout RPC has an incorrect stock comparison. In the
Supabase Dashboard SQL Editor, run the complete
`supabase/fix_checkout_stock_comparison.sql` file once. It fixes both checkout
RPC signatures if installed, without changing stock counts or existing orders.
Keep the corrected `item_modifiers.sql` and `offline_order_sync.sql` for fresh
installs. Restarting Flutter alone cannot update the remote PostgreSQL function.

After the SQL succeeds, retry the bill once. Checkout must save the order before
the printer is called; a connected COM port does not bypass a failed checkout.
Use the printer dialog's **Test print** to check the printer separately without
creating an order. A connection or accepted bytes alone do not prove that paper
was printed. Check Order History before retrying after an uncertain network
response to avoid a duplicate bill.

## Run locally

Obtain the **anon/public** key from Supabase Dashboard > Project Settings > API,
then replace the placeholder SUPABASE_ANON_KEY in the root `.env` file.
For a fresh checkout, copy `.env.example` to `.env` first. Then run:

```powershell
flutter pub get
flutter run
```

`main.dart` loads `.env` before initializing Supabase. Missing values and the
placeholder key stop startup with a configuration error. Restart the app after
editing `.env`. CI must create `.env` before building, because it is ignored by Git.
The file is bundled as an app asset, so use only a Supabase public/anon key;
never place service-role keys or other server secrets in it.

## Order types and inventory migration

Before running this version, apply the entire `supabase/checkout_order.sql` file
in Supabase SQL Editor. It adds `orders.order_type`, nullable
`items.stock_quantity`, constraints, and replaces the checkout RPC. Existing
items remain untracked (NULL); tracked items with zero stock cannot be sold.
The low-stock UI threshold is 5 units. To enable tracking, set a specific item's
`stock_quantity` to a nonnegative integer in Table Editor. Set it to NULL to
disable tracking. No categories are automatically assigned stock values.

The RPC accepts `p_payment_method`, `p_items`, `p_order_type` (defaults to
`takeaway`), and `p_discount_amount` (defaults to zero). It locks items in UUID order, validates all lines and current prices,
checks stock, writes the order and lines, and deducts stock in one transaction.
Any failure rolls back the whole transaction, including stock changes. It returns
the order number as before. Menu prices changed since loading require a retry
by removing and re-adding the affected line from the refreshed menu. Stock is
refreshed after successful and failed checkouts; existing cart lines are retained
on failure for correction.

This function uses SECURITY INVOKER and retains the project's existing access
model. The caller needs SELECT and UPDATE access on items, INSERT and RETURNING
access on orders, INSERT access on order_items, and the order_number sequence
privileges, with appropriate RLS policies. The migration does not grant anonymous
stock writes or disable RLS. Login is currently bypassed, so a sessionless client
may be denied by existing policies. Apply policies for your intended staff access
model before testing checkout.

The publishable key cannot run SQL migrations. Remote migration execution and
concurrent database checkout have not been verified. To validate in a test
database: sell tracked stock down to zero; attempt an oversized checkout and
confirm no order/line/stock changes; run simultaneous sales against the last unit
and confirm only one succeeds; check each order type and untracked items.
Checkout retry idempotency and durable receipt reprints are not implemented;
check order history after a network timeout before retrying a sale.

## Feature folders

## Adding items and receiving stock

1. Apply `supabase/checkout_order.sql`, `supabase/inventory.sql`, and
   `supabase/stock_adjustments.sql` in that order in Supabase SQL Editor.
   These install atomic checkout, stock receipt, and stock loss RPCs.
2. Restart the app and choose **Admin → PIN → Inventory & Menu**.
3. Choose **New category** (e.g. Beverages), then **New item**. Enter the name,
   category and selling price. Enable **Track stock** and enter opening stock
   for counted items; leave it disabled for made-to-order food.
4. On any item choose **Add stock**, enter the received quantity, and save.
   This adds to current stock only for tracked items. **Add stock** is disabled
   for untracked items, and the RPC rejects receipts for NULL stock. Tracking is
   chosen explicitly when creating an item. Zero opening stock is allowed;
   subsequent stock receipts must be positive whole numbers.
5. Return to POS; categories/menu/stock refresh automatically.

For packaged goods with a printed selling price, apply
`supabase/stock_price_batches.sql` after the checkout, modifiers, party-price,
cash-tender, correction/void, and shared-stock migrations. Existing tracked
stock is retained as the oldest price batch. Each later **Add stock** receipt
can carry a new printed selling price. POS sells the oldest batch first and
automatically splits a bill into separate old-price and new-price lines when a
quantity crosses the batch boundary. Voids and receipt corrections restore the
original price-batch quantities.

Supplier purchases use the same FIFO pricing. In **Record supplier purchase**,
selecting a tracked item shows its current selling price. Leave **New selling
price** blank to receive that stock at the current printed price, or enter the
new printed price for the received case/carton quantity. Apply the latest
`supabase/supplier_purchase_stock_conversion.sql` and then
`supabase/supplier_returns.sql` after `supabase/stock_price_batches.sql` so
supplier receipts also create price batches.

Supplier returns are batch-specific. Choose the item and then the old/new
purchase batch; its recorded supplier cost calculates the return credit and
the returned quantity is removed from that exact selling-price batch. The
credit stays pending until the same supplier next supplies the same inventory
item, then it is deducted automatically from that purchase invoice. Legacy
pooled stock is shown as an inferred legacy link when an exact historical
supplier batch was not recorded.

For tracked beverages/cigarettes, use the orange loss icon beside **Add stock**
to record damaged, expired, lost/missing, or other stock. Enter a positive
quantity and optionally add a note. Untracked items do not show this control,
and the quantity cannot exceed current stock. The RPC atomically updates
`items.stock_quantity` and writes a `stock_adjustments` audit row with reason,
note, before/after quantities, and timestamp. Recent adjustments appear in the
dialog; inventory refreshes after a successful save. Use **Stock history** in
Inventory to browse all recorded losses in newest-first order. Search by item,
reason or note, expand a row to read its note and stock movement, and load older
records in pages. Item names are snapshotted with each adjustment so later menu
renames do not rewrite the ledger.

Inventory lists all items, including unavailable ones. Receipt additions use an
atomic SQL increment so concurrent checkouts and receipts do not overwrite each
other's stock counts. Existing RLS and caller privileges apply: SELECT/INSERT on
categories/items for creation, and SELECT/UPDATE on items for stock receipts.
No database permissions are broadened by the script. SQL has not been applied
remotely; if saving is denied, configure access policies for your intended staff
role in Supabase. Login remains bypassed as previously requested.

If a tracked item is readable but Add stock reports `Item not found or stock
access denied`, the invoker RPC's `SELECT ... FOR UPDATE` may be filtered by
missing UPDATE policies. For the current login-bypassed development build only,
`supabase/stock_access_development.sql` provides the tracked-stock UPDATE policy,
column-scoped stock grant, and development read/insert access to the adjustment
ledger. It permits public-key callers to record stock changes and inspect the
ledger; it is not a production staff authorization model. Do not use these
anonymous policies for a deployed shop. Replace them with authenticated staff
policies and review broader grants/restrictive policies. The file includes
comments for removing temporary policies. Applying migrations does not change
existing quantities.

If an adjustment save returns an ambiguous network error, refresh inventory and
inspect recent item adjustments before retrying to avoid recording the same loss
twice.

## Suppliers and accounts payable

From **Admin → Suppliers**, create or edit supplier contact profiles, mark old
suppliers inactive, and view invoice history and balances. **Record purchase**
stores an invoice with one or more goods lines, purchase date/reference, and
notes. **Record payment** accepts partial or full payments against that invoice;
the remaining amount is calculated as invoice total minus recorded payments.
Concurrent payments lock the invoice and cannot exceed its outstanding balance.
The history expands to show purchase lines and its payment records. The shared
date controls filter the selected supplier's history by today, week, month,
year, or a custom range. A purchase appears when its invoice date or one of its
payment dates is in the selected range; invoice Paid/Outstanding values remain
lifetime totals. The supplier summary cards recalculate for the selected range:
invoice count/value, payments made in the period, and current amount due on the
invoices shown by that period.

Apply `supabase/business_accounts.sql` first, then `supabase/suppliers.sql` in SQL Editor, then
`supabase/suppliers_access_development.sql` for the current login-bypassed
development setup. The first file creates supplier, invoice, line, and payment
tables plus transactional SECURITY INVOKER RPCs. The second grants temporary
anonymous access for local/development use only. Replace those grants and RLS
policies with authenticated staff permissions before deployment. These purchase
records track payables and do **not** add items to inventory. Each actual supplier
payment automatically creates a linked `Supplier payment` expense in the same
database transaction. A partial payment records only the amount paid; an unpaid
invoice does not affect expenses. Historical payments are backfilled once when
the updated migration is applied. Linked expenses cannot be voided separately;
manage supplier payments from their supplier purchase history so the payable and
expense ledger remain consistent. Inspect delivered goods and receive tracked
sale items separately through Inventory. No remote migration has been applied by
the agent.

Each supplier profile has a **View analysis** action for the active date range.
It compares stock ordered, payments and returned value in one daily/monthly
timeline, summarizes outstanding shown invoices and split-payment behavior, and
lists the exact purchase/payment/return dates below the chart. The analysis is
calculated from the supplier history already returned by the server and does not
create or alter accounting records.

For a visual preview, apply `supabase/sample_suppliers_data.sql` after both
supplier setup scripts. It adds three illustrative suppliers with itemized
invoices, partial/full payments and sample payable balances; fixed IDs make
reruns non-duplicating. It adds linked demo expense entries for the sample
payments, but does not change stock or orders. Remove only the seeded supplier,
payment and linked finance IDs to clear this demo data after review.

## Sample menu

Apply `supabase/sample_data.sql` in Supabase SQL Editor after the schema
migrations. It inserts 7 categories and 26 realistic Sri Lankan shop menu entries
with illustrative LKR prices. Re-running preserves existing matching records.
Food is untracked; short eats, bottled drinks, desserts and cigarettes have
opening stock. Two low-stock examples and a sold-out iced coffee demonstrate UI
states. These are demo values, not current price recommendations.

`supabase/sample_menu.json` is the equivalent seed dataset for
`supabase/seed_sample_menu.ps1`. The REST script reads local `.env` and preserves
existing records; use it only when the configured caller has INSERT/SELECT
permissions. The attempted seed in this session was rejected with HTTP 401 on
the first category insert. The SQL Editor path is required with current access;
no permissions were changed. No sample orders are inserted into sales history.

## Project folders

## Tablet ordering workspace and discounts

If SQL Editor shows menu records but the POS has zero categories/items, run
`supabase/menu_read_access.sql`. It grants only menu SELECT access and creates
read policies for anon/authenticated clients, because login is currently bypassed.
It verifies visible row counts as anon and lists existing policies for diagnosis.
It does not grant inventory writes or checkout permissions. Existing restrictive
policies may still deny reads; review them if the verification counts remain zero.
The menu including stock is publicly readable after applying this script.

The POS now uses a dark three-column workspace: expandable categories and their
items on the left, searchable large item cards in the middle, and the editable
bill on the right. At widths below 950 logical pixels, Menu/Bill tabs and a
category drawer keep controls accessible. Category icons are used for item art;
the current schema has no product photo field.

Choose **Add discount** to apply a fixed rupee amount or a percentage of the
current subtotal. Percentages are converted to a fixed amount rounded to cents;
later quantity changes retain that amount, capped at the new subtotal. Removing
all items or clearing the bill removes the discount. New order/Clear bill asks
for confirmation before discarding items. Order type and payment method remain
available above the bill.

Run the updated `supabase/checkout_order.sql` again before checking out with this
app version. It adds `orders.discount_amount`, replaces the previous RPC overload,
validates the discount against the subtotal, and persists `total_amount` as the
discounted amount. `order_items.subtotal` remains the gross line amount. Receipts
include subtotal, discount and payable total. This SQL update has not been
applied remotely in this session.

## Folder layout

## Category icon selection

Apply `supabase/category_icons.sql` in Supabase SQL Editor before running this
version. It adds `categories.icon_key` (default `food`) and reloads the API schema.
Existing categories receive a generic food icon; no category-name guessing is used.

In Inventory, **New category** includes a selectable grid of 51 offline food
symbols (Material icons plus purpose-drawn regional dishes). **Category icons**
opens existing categories so their icons can be changed.
Every item automatically inherits its category icon on POS cards, category lists,
inventory rows and the item-creation category selector. An icon change refreshes
Inventory and the POS reloads on return. Item-level icon selection is intentionally
not included. Unknown/missing icon keys display the generic food icon.

Keys such as `rice`, `coffee`, `drink` are persisted, not font code points or
category names. IconData references are constants for Flutter release icon
tree-shaking. No images, network icon downloads, or new packages are needed.

The picker now has search (including selected Sinhala food-name aliases), group
filters, a selected-icon summary, and a two-row paginated grid. Filters wrap to
fit rather than clipping horizontally; Previous/Next buttons show more icons
without partial card rows or an inner scrolling viewport. Koththu uses
the new `koththu` key and a different glyph from `noodles`; the old combined
`noodles` entry keeps its key/glyph and is labelled Noodles. Existing saved
categories are not rewritten: choose Koththu in Category icons when appropriate.
New choices include fried rice, rice & curry, biryani, meal packs, roti, hoppers,
string hoppers, pittu, curries, eggs, salads, sandwiches, rolls, fries, juices,
soft drinks, milkshakes, milk, puddings, cookies and BBQ. These are vector symbols
rather than product photos. No new SQL migration is
needed if category_icons.sql has already been applied.

Regional food artwork uses `CategorySymbol` consistently across picker previews,
POS cards/sidebars, Inventory rows/category lists and the item category dropdown.
Biryani is a rice mound with egg/chicken, koththu uses chopped pieces and spatulas,
hoppers use a bowl-shaped pancake, string hoppers use noodle nests, and pittu uses
rice cylinders. Devilled dishes have a pan/chilli icon; chicken, fish, prawns,
beef, pork and soup are now separate options. Roti, rice & curry, fried rice,
rolls, sandwiches, fries, pudding, milkshakes and iced coffee also have custom
food artwork. Persisted keys are unchanged for old options; the drawing updates
automatically without resaving existing categories.

Category creation needs INSERT/SELECT access, while changing icons needs
UPDATE/SELECT access with appropriate RLS policies on categories. The migration
does not grant anonymous writes. Live SQL deployment and category saves must be
verified on your Supabase project; no administrative connection is available here.

If Edit category icon reports no returned row / `Cannot coerce the result to a
single JSON object`, UPDATE may have been filtered by RLS. Refresh first to rule
out a removed category. For the currently login-bypassed development app,
`supabase/category_icon_access_development.sql` adds a column-scoped icon grant
and update policy for anon/authenticated. It allows public-key callers to edit
category icons; replace with staff-only permissions before production. Existing
broader grants or restrictive policies must also be audited. No category values
change merely by applying this policy script.

## Feature tree

## Dashboard and Income & Expenses

Apply `supabase/business_accounts.sql` after `checkout_order.sql`. It creates the
income/expense ledger and three SECURITY INVOKER RPCs: get_business_report,
add_finance_entry and void_finance_entry. The report requires orders SELECT and
ledger SELECT; adding entries requires ledger INSERT/SELECT; voiding requires
UPDATE(voided_at)/SELECT with matching RLS policies. Ledger RLS is enabled.

Then apply `supabase/finance_categories.sql` and, for the current login-bypassed
development build, rerun `supabase/business_accounts_access_development.sql` so
the public-key client can list and manage categories. Finally run
`supabase/sample_finance_categories.sql` once to add starter income and expense
categories. In Income & Expenses, **Manage categories** opens its own page in
the Admin workspace; it is also listed under Income & Expenses in the sidebar.
The page lets staff add or archive type-specific categories; entry forms only allow selecting active
categories of the matching type. Existing ledger entries retain their category
name snapshots when a category is archived. Supplier payment expenses remain
system-created under “Supplier payment” and are not manually selectable.

For the currently login-bypassed development app only,
`business_accounts_access_development.sql` supplies anonymous/authenticated read,
insert and void policies. This exposes sales/ledger data and permits manual
entries to anyone with the public key. Replace development grants/policies with
approved staff authorization before production. Neither migration has been
applied remotely by the coding agent.

Open **Admin → Dashboard** from the POS toolbar after entering the admin PIN. Today,
This week, This month and This year reset the range to the current Sri Lankan
calendar period; Choose day/week/month/year selects a date in a historical period,
arrows move between periods, and Custom range accepts an inclusive start/end.
Weeks run Monday–Sunday. Reporting uses Asia/Colombo regardless of device timezone.
Long ranges use monthly buckets; shorter ranges use daily buckets.

Open **Admin → Daily report** for the one-click end-of-day view. It is always
restricted to one Sri Lankan business day and includes sales, other income,
expenses, net balance, completed orders, discounts, average bill, payment and
service breakdowns, best-selling items, and highest expense categories. Use the
previous/next buttons or calendar to inspect another day, and **Today** to return
to the current business day. This view reuses the business report data and does
not create a second set of totals.

Net sales sums completed orders' already-discounted total_amount. Cancelled or
other statuses are excluded. Discounts are displayed separately and never
subtracted twice. Total income = net sales + manually recorded other income.
Net balance = total income − recorded expenses; this is not cost-of-goods profit,
because item purchase costs, stock valuation and inventory consumption costs are
not tracked. Record actual spending (e.g. purchases/rent/salaries/utilities) as
expenses. Do not re-enter POS sales under Other income. Taxes are not calculated.

The dashboard includes a **Best-selling items** horizontal bar chart for the
selected business-date range. It ranks up to eight products by quantity sold and
shows the completed-sale line total beside each bar. It uses saved item-name
snapshots, so renaming an inventory item does not rewrite older sales. Apply
`supabase/top_selling_products.sql` after checkout and order-history migrations.
The function uses the existing orders/order_items/items read access policies;
without the migration or permissions, the rest of the dashboard still loads and
the chart shows a setup hint.

Open **Income & Expenses** in the same admin sidebar to add manual income or
expenses, search/filter the loaded history, and void incorrect entries. The
sidebar and selected reporting range remain in the same workspace when switching
between Dashboard and Income & Expenses; there is no duplicate Sales & Accounts
overview. Manual entries have an entry date, type, category, amount and note. A UUID per
form submission prevents duplicate inserts when retrying the same form after a
network error. Reopening a new form generates a new ID; check history before
re-entering an uncertain save. Voiding preserves history but removes an entry
from totals. Backdated entries affect their recorded date, not their creation
timestamp. The history panel shows the latest 100 entries in the selected range,
including voided entries; aggregate totals cover every matching row, not just
the visible history or PostgREST's 1000-row page limit.

The database report aggregates sales and ledger rows in one SQL snapshot.
Financial amounts are returned as integer cents. Date bounds use half-open UTC
timestamps derived from Sri Lankan dates. No remote ledger writes or production
financial data were used for verification. Test the SQL on a staging database:
check midnight boundaries, all order types/payments, cancelled orders, discounts,
more than 1000 sales, duplicate request IDs, backdated entries and void/reports.

## Source folders

## Demo financial history for report previews

After the accounts migrations, run `supabase/sample_accounts_data.sql` in SQL
Editor. Existing menu items are required (`sample_data.sql` supplies a sample
catalog if needed). The script inserts roughly 13 months through the current
Sri Lankan day: varied takeaway/dining/party orders, cash/card/transfer,
discounts, cancelled examples, and dated ledger income/expenses such as delivery
fees, ingredients, beverages, transport, gas, utilities, rent and wages. Voided
ledger examples demonstrate exclusions. Counts depend on the day and available
menu, typically over 5000 orders and 1200 ledger entries.

Every inserted order/ledger record has `demo_batch = thalarana_accounts_demo_v1`;
ledger notes also start with `[DEMO]`. These fictitious records are included in
normal report totals for preview. Do not treat them as actual revenue. Historical
order items use current menu prices only as illustrative prices. The seed does
not call checkout or deduct current stock. Existing records are not overwritten.
Deterministic date/slot IDs make re-running skip existing demo records. New dates
can be added on a later run. Financial IDs are checked against conflicting
non-demo records before inserting. The entire seed is one transaction.

Open Admin and refresh, then try Today/This week/This month/This year or dates
inside the seeded window. SQL output includes demo counts and the Today report.
The database's current Sri Lankan date controls the seed window, not a hardcoded
screenshot date.

When finished previewing, run `remove_sample_accounts_data.sql` to remove only
the tagged demo bills, their lines and demo ledger entries. Menu, current stock
and non-demo records stay intact. Receipt sequence numbers are not reset; demo
inserts/cleanup can leave receipt-number gaps. Cleanup is optional and was not
run against the connected project.

Seed/report SQL was executed in an isolated local PostgreSQL engine (PGlite),
checking bill/line agreement, report arithmetic, rerun idempotency, unchanged
stock and cleanup preserving non-demo records. This is not live Supabase/RLS
verification: no SQL admin connection is available to apply the seed remotely.

## App structure

## Daily Cashier Summary

Run `supabase/daily_sales_summary.sql` after the orders/order_type migration.
It adds `get_daily_sales_summary(p_date date)`; omitting the parameter uses the
current Sri Lankan day. It is read-only and SECURITY INVOKER, so existing orders
SELECT grants/RLS still apply. For the login-bypassed development build, the
orders report-read policy in `business_accounts_access_development.sql` supplies
access; use staff-only policies in production. No remote SQL was applied here.

**Cash Drawer** on POS opens a compact cashier dialog without an Admin PIN.
The cashier enters the counted opening float or closing cash. The Admin Cash
Drawer page shows shift totals, cash movement controls, recent paid-in/out
history with reasons, timestamps and linked accounting entries, and earlier shift tallies. The shared
Today/week/month/year/custom date controls filter both histories by Sri Lanka
date (movement time or shift opening time). Use **Show older** to load more
within the selected range. For **Cash paid in/out**, choose **Cash transfer only**
when moving existing money between the drawer and another location (for example,
a bank deposit or float). Choose **Other income + cash in** or **Expense + cash
out** and an active finance category when this is a new business receipt or
cost. The reason is also saved as the linked Income & Expenses note. A linked
cash expense counts once in the expected drawer balance; its finance entry
remains visible in the accounts history and business reports. Do not separately
record an expense, income or supplier payment already entered elsewhere.
Supplier payments and ordinary cash expenses affect the drawer automatically.
Linked account entries cannot be voided on their own while their physical drawer
movement remains recorded.
The Admin Dashboard's Today filter and the Admin **Daily report** use the same
report source. The older sales-only cashier summary remains outside navigation;
the Daily report is the complete admin end-of-day view.
Cash expenses now ask for a payment method; only cash expenses affect the drawer.
Supplier payments are already classified by payment method. Older manual expenses
with no payment method are intentionally excluded from drawer reconciliation.

Apply `supabase/cashier_shifts.sql` after `business_accounts.sql`,
`finance_categories.sql`, `suppliers.sql`, and the latest checkout/order sync
migrations. Then apply `supabase/cashier_shift_once_per_day.sql` and
`supabase/cash_drawer_finance_link.sql`, in that order. The latter adds an atomic,
retry-safe cash movement with an optional finance entry, and excludes linked
expenses from the separate cash-expense subtotal to prevent double subtraction.
The one-per-day migration allows only one shift opening per Asia/Colombo calendar
day, even after closing. Existing
duplicate-day shifts remain in history but cannot be reopened on that day.
For this login-bypassed development app, also apply
`supabase/cashier_shifts_access_development.sql`. It grants public-key callers
cashier-shift access and must be replaced with staff-authenticated policies
before production. The SQL migrations are local files and have not been applied
to the connected Supabase project in this workspace.

Offline bills remain available, but a shift cannot be opened or closed while
unsynced local bills exist; sync them first so they are attributed to the right
shift. Cash payment checkout sends the printer's drawer-pin-2 pulse when a
printer is connected. The receipt printer must physically support and be wired
to a cash drawer; hardware behavior still needs testing on the actual tablet and
printer. The separate **Admin** navbar action remains PIN protected.

The cream grand-total panel, orange accents and dark-green cards show cash,
card, bank-transfer sales, completed order count, and takeaway/dining/party counts
and revenue. Unknown/null methods or types are grouped under Other rather than
dropped. Empty days show zero values. Only completed orders contribute; stored
net totals already include discounts. Server aggregation covers all matching
orders, even beyond REST row limits. Midnight boundaries are computed with
Asia/Colombo timestamps and an exclusive end boundary.

This is a calendar-day summary, not a saved open/closed shift or physical till
reconciliation: opening floats, cash paid in/out, refunds and counted-cash
discrepancies are not tracked. There is no destructive reset-shift control.
Changing dates or pressing Today never deletes transactions.

SQL was tested against local PGlite PostgreSQL for midnight inclusion/exclusion,
cancelled orders, empty days, unknown groups, 1500-row aggregation and RLS
visibility. Flutter tests cover totals, stale-response protection, responsive
layouts and date-navigation/reset-to-today. Live Supabase deployment remains
unverified.

## App modules

### Admin Dashboard

Admin Home uses the existing dark-green/cream/orange theme with a left navigation
panel on wide tablets (1100+ logical pixels), wrapping navigation buttons on
portrait/narrow screens, adaptive summary cards, an income/expense line chart,
payment donut and service-type breakdown. All sections scroll on short screens.
The interactive chart appears before the summary cards. Sales, other income and
expenses are separate currency lines on the left axis; completed-order counts
use their own right axis. Date/month ticks appear below the plot. Tap, drag or
hover to inspect an actual bucket, use previous/next point buttons for precise
selection, or open View full details for a larger scrollable view. Monthly
buckets display month/year rather than presenting monthly totals as one day's sales.

Existing and fresh installations must run
`supabase/business_report_hourly_trend.sql` in Supabase SQL Editor **after**
`business_accounts.sql` and `business_report_order_trend.sql`. This final
migration adds per-bucket `order_count` and enables the `hour` bucket used by
Today. Running either older report script afterwards overwrites the RPC with a
day/month-only definition, so rerun the hourly migration last. The upgrade only
replaces the report function, preserves SECURITY INVOKER/RLS and existing data,
and can be rerun. The app retries Today using a daily bucket for compatibility
with an older RPC, but the hourly migration is required for the full intraday
chart. Until the RPC supplies counts, the UI marks
order timeline values unavailable; it never invents zero counts or derives
daily counts from the overall total. No remote migration was run by the agent.
Shared Today/week/month/year, previous/next period, Choose day/week/month/year and
custom-range filters query the existing `get_business_report` RPC through
AccountsRepository, using Sri Lankan dates. Current periods end today.
No new SQL, dependencies or sample production figures are introduced. Summary
cards show net sales, other income, total income, completed orders, recorded
expenses and net balance. Discounts, average bill, payment counts and service
breakdowns are also available;
net balance is not stock-cost profit. Errors show Retry instead of fabricated
zero data. Empty reports show genuine zero/empty states, and stale responses
cannot overwrite a newly selected period. Refresh and returning from an admin
section reload the selected period; rotation preserves it.

Income & Expenses includes a finance-only analysis for the selected report
period. It compares other income and recorded expenses in a grouped timeline,
shows their finance balance, and ranks income and expense categories by amount,
entry count, and percentage. Completed sales are intentionally excluded from
this panel. Apply `supabase/business_report_hourly_trend.sql` last to return both
category breakdowns and the full hourly Today timeline.

## Admin PIN navigation gate

The POS Admin navbar action requires a four-digit PIN via the
reusable `showAdminPasscodeDialog(context)`. Billing and Cash Drawer stay open without a PIN.
Each fresh entry from POS prompts again; there is no permanently unlocked admin
flag. Admin Home is the protected entry. Dashboard, Daily report, Income & Expenses,
Order History and Inventory & Menu switch inside the same admin shell. The sidebar stays on the
left on wide screens; narrower tablets show wrapping navigation above the page.
Inventory categories appear in a right panel when space permits, or horizontal
filter chips on narrow screens. History and inventory load on first opening and
retain their search/filter state across section changes and rotation. The top
Refresh action reloads the active section. Back to POS ends the visit. Sections do not prompt for the PIN again
within that visit. Leaving Admin reloads the POS menu to include inventory changes.
Inventory is reached only through Admin Home; there is no POS toolbar or overflow-menu shortcut.
Refresh and Printer setup remain adjacent on the POS toolbar;
there is no unguarded link from Cash Drawer. Cancel, Back and outside dismissal
leave the user on POS. Repeated navbar
taps cannot stack multiple PIN prompts.

Configure `ADMIN_PIN` in local `.env` (default initial PIN is `1234`), then fully
restart the app to reload it. Use exactly four digits; leading zeroes are valid.
An explicitly malformed configured value fails closed. The field masks input by
default; press and hold the eye button to reveal it, then release to hide it.
The action preserves the typed digits and cursor. The eye button has no hover tooltip
that could cover the PIN field.
Wrong submissions clear and re-mask the PIN, and each new dialog starts masked.
The centered field uses equal lock/eye icon areas and remains scrollable with the
tablet keyboard open. It allows digits only, limits to four characters, and disables copy/selection and
keyboard suggestions. Five incorrect attempts cause a 30-second in-memory
cooldown shared across dialog reopenings; app restart resets this local state.

This is a local convenience gate, not backend authorization. `.env` is packaged
as an app asset and a determined user can inspect it; do not rely on this PIN to
secure Supabase data. Keep approved staff authentication/RLS in production and
remove the temporary anonymous development policies when deploying. No database
schema or Supabase policy is changed by this feature.

## Order History & Receipt Reprint

### Correct the last issued bill before a new order

After **Place order & print**, the POS keeps the issued bill visible. Without a
printer, database saving still completes and the bill can be printed later.
Before starting **New order**, tap **Admin PIN · Correct bill** on the current bill,
enter the admin PIN, remove the unwanted item and add the replacement. Tap
**Save corrected bill**. The saved order keeps the same receipt number; its lines,
amount, discount, service/payment selection and tracked stock are updated in one
Postgres transaction. The previous receipt is retained in `order_corrections` for
an audit trail. If saving fails, the editable bill stays open so it can be fixed
and retried. **New order** leaves the corrected bill in history and clears only
the local POS bill.

### Correct an earlier bill after later orders have been placed

Open **Admin (PIN) → Order History**, find the receipt by date/number and open
its details. Tap **Correct order** and enter the Admin PIN again. A full-screen
POS workspace opens with the selected receipt already loaded in its bill panel.
Use the same category/menu grid and quantity/remove controls as a new bill;
portrait tablets use Menu and Bill tabs. The editor uses current menu prices;
unavailable items must be removed. Set the discount, payment method and service
type, then tap **Save corrected bill**. The dark confirmation offers **Save only**
and **Save & print**. Printing fetches the updated saved receipt and sends it to
the connected thermal printer; if no printer is connected or printing fails,
the corrected sale stays saved and can be reprinted from Order History. The
original receipt number and date stay
the same. The correction RPC atomically replaces its lines and adjusts tracked
stock, while leaving later orders untouched. After saving, the app reads the
receipt back and checks the items, quantities, payment, service type, discount,
total and original receipt number. A mismatch stays visible in the bill panel;
the Save button is locked to prevent a duplicate correction audit until the
receipt is inspected. Saving or confirming **Back to POS** returns to the main
POS screen. The Leave confirmation uses the same dark panel/green action style
as the correction confirmation, including when Android Back is pressed.
**Reprint Receipt** remains available in Order History;
a printer is not required to save the correction. Corrections are recorded
in `order_corrections`. This action requires the SQL migration below and remains
unsafe for production while the app uses anonymous Supabase access.

POS menu, Inventory, Order History and receipt details, Cash Drawer, and Admin
Dashboard/Income & Expenses refresh after relevant successful writes in this
app. While a screen remains open it also polls every 30 seconds so writes from
another device appear without enabling Supabase Realtime. Returning to an
admin section reloads it. Manual **Refresh** buttons remain available. These
updates require a working connection; a failed save is shown in the correction
bill panel rather than treated as completed.

Apply `supabase/correct_issued_order.sql` in Supabase SQL Editor after the latest
`checkout_order.sql` and `order_history.sql`. It has **not** been applied remotely.
Authenticated staff need the table UPDATE/DELETE/INSERT RLS and grants listed in
the migration. The current app bypasses sign-in; only for testing with that setup,
`supabase/correct_issued_order_development.sql` grants anonymous correction rights.
**The local Admin PIN cannot secure the Supabase RPC** against direct API calls.
Remove the development grants/policies and use authenticated staff RLS before
deployment to a shop. No printer is needed to test database totals and stock.

### Void a bill and review audit events

From a completed receipt in Order History, select **Void bill**, enter a reason,
and confirm with the Admin PIN. The database keeps the order and its receipt
lines, writes an immutable receipt/reason snapshot, and changes the order status
to `voided` atomically. Existing sales summaries only count `completed` orders,
so a voided bill leaves revenue and completed-order totals. Tracked goods are
returned to stock only when staff explicitly select that the unopened goods are
resellable; prepared food is not automatically put back into stock.

The Admin Home **Audit log** combines bill voids, corrections, tracked-stock
adjustments and item price changes. A database trigger records old/new menu
prices whenever `items.price` is updated, including changes made outside this
screen. Stock wastage/adjustment remains in the existing stock adjustment log.
For a paid bill that has already been refunded in cash/card, record the actual
refund separately in Income & Expenses; voiding a sale does not move money or
create a refund payment.

Apply `supabase/void_orders_audit.sql` after `correct_issued_order.sql` and
`stock_adjustments.sql`. For the current sign-in-bypassed app only, apply
`supabase/void_orders_audit_development.sql` to enable the anon client. These
development grants and the Admin PIN are not server-side authorization; remove
them and configure authenticated staff policies before production. Neither SQL
script has been applied to the live Supabase project.

Apply the **updated** `supabase/checkout_order.sql`, then `supabase/order_history.sql`
in SQL Editor. They add receipt-name snapshots and line positions to order_items,
update checkout to store those values, and install get_order_history and
get_order_receipt. Both read RPCs are SECURITY INVOKER. Existing SELECT policies
for orders/order_items/items are required. For the current login-bypassed
development backend only, `order_history_access_development.sql` supplies sales
and receipt-line read access to public-key callers. Replace it with approved
staff RLS in production. No remote migration was applied by the agent.

Open **Admin (PIN) → Admin Home → Order History**. Cash
Drawer has no link to this page. Like Business Overview, Today/This week/This
month/This year presets reset to the current Sri Lankan calendar period.
Previous/Next period arrows move through historical days, Monday–Sunday weeks,
calendar months or years. Choose day/week/month/year opens a calendar; select any
date within the desired period, up to today. Calendars/range pickers show future
months/years (up to ten years ahead) with future days greyed out and unselectable;
manual date input also rejects future dates. The report's Next-period control
stops at the current period. Custom range accepts inclusive start/end dates;
Edit range reopens that selection. Search/type filters persist while changing
periods, and every new period resets list pagination. Search a numeric receipt number (optionally prefixed #), a full
or nonnumeric partial order UUID, or an order type. A separate type selector
filters takeaway/dining/party. Only completed orders are returned. Indexed
keyset pagination returns 25 headers at a time; Load more uses created_at + UUID
to handle tied timestamps. Receipt lines are fetched on demand when an order is
opened, avoiding downloading every receipt for the history listing.

Details show the full UUID, receipt number, Sri Lankan timestamp, payment/type,
quantities, historical unit prices/subtotals, discount and total. Reprint Receipt
uses the existing 80mm ESC/POS printer pipeline with the saved data, feeds and
cuts paper. Printer setup lists paired Android Bluetooth devices or, on Windows,
outgoing Bluetooth serial (COM) ports. On a Windows PC, pair the printer in
Bluetooth settings first, then open the POS printer button, select its outgoing
COM port and press **Test print**. The app uses 9600 baud, 8 data bits, no
parity and one stop bit. Windows may show a paired printer as "Not connected"
while its COM port is closed; opening the port in POS establishes the session.
Select the port again after restarting the app. Windows Bluetooth serial support
requires a printer exposing the Bluetooth SPP service; a Windows printer queue
or Bluetooth LE-only device is not the same connection. Confirm actual paper
output before relying on receipt or cash-drawer commands. Reprinting
never calls checkout, changes sales, or deducts stock. Incomplete receipts or
financial mismatches disable reprinting rather than printing an incorrect bill.
Concurrent print submissions are rejected while bytes are being sent.

New checkout printing now fetches its saved receipt too, ensuring the original
and reprint share the same timestamp, snapshots, prices and formatter. If no printer
is connected, the bill still saves and can be reprinted later from Order History.
If saving succeeds but receipt retrieval/printing fails, the app keeps the issued
bill and reports its number; retry printing from Order History rather than creating a
second order. Menu renames/prices do not affect new receipt snapshots.

Legacy orders had no name snapshots or line ordering; their original item names
cannot be reconstructed. Their saved financial amounts/time remain original,
but details explicitly warn that names come from the current menu and ordering
may differ. The migration does not backfill current names as false originals.
Receipt bytes/layout versions are not archived; duplicates use the current
shared layout, not a historical binary copy. Default ESC/POS text encoding may
not support every script; physical printer/codepage validation is still required.

Validated locally against PostgreSQL/PGlite for snapshot persistence after menu
rename/price changes, checkout stock deduction only once, original line order,
Sri Lankan date bounds, cancelled exclusion, ID/number/type search, tied-cursor
pagination and RLS visibility. Flutter tests verify print payloads, deterministic
receipt bytes, incomplete receipt rejection, responsive detail/history UI and
stale-pagination protection. Live Supabase/RLS and physical printing were not
tested in this workspace.

## Android tablet layout

The existing dark/green POS adapts to available **logical width**, including
Android display scaling, portrait/landscape rotation and smaller windows:

- 1200+ px: category sidebar, menu grid and bill side by side.
- 950–1199 px: category drawer, menu grid and bill side by side.
- Below 950 px: category drawer and Menu/Bill tabs with a bill item count.
- Below 600 px: POS toolbar actions move into a menu.

Search and cart values survive rotation. Inventory/history headers scroll with
their lists when vertical space is short. The bill remains reachable by scrolling
when the keyboard reduces its viewport. System navigation/cutouts use SafeArea;
forms keep their input while rotating and can scroll above the keyboard.
Orientation is not locked; the Android activity already handles configuration
changes and uses `adjustResize`.

Run `flutter test --no-pub --concurrency=1` and `flutter analyze --no-pub`.
Tablet layout tests include 600×960, 960×600, 800×1280, 1280×800, 1024×600 and a
600×480 window, 130% text, keyboard insets, rotation, and form/receipt dialogs.
Before release, install the Android SDK, build/run on the target tablet, enable
auto-rotate, and check the keyboard, gesture navigation, Bluetooth and printing.
Widget tests do not replace physical-device validation.

```text
lib/
  core/       # shared config, theme, reusable widgets
  features/
    auth/     # staff authentication
    pos/      # tablet order entry
    orders/   # active and historical orders
    printer/  # Bluetooth receipt printing
```

## Menu item add-ons (extra cheese, meat portions, etc.)

In Admin → Inventory & Menu, use the tune/sliders button on a menu item to add
priced extras or hide an old option. On the billing screen, selecting an item
with extras opens a quantity picker; the selected extras are charged per parent
item and appear under that item on the bill, receipt, and receipt history.
Checkout validates extra IDs and prices in PostgreSQL and stores a name/price
snapshot on each `order_items` line. Hidden options remain in the historical
receipt snapshots.

Apply the database scripts in this order in Supabase SQL Editor:

1. `supabase/checkout_order.sql`
2. `supabase/item_modifiers.sql`
3. `supabase/order_history.sql`
4. `supabase/correct_issued_order.sql`
5. `supabase/offline_order_sync.sql`
6. `supabase/void_orders_audit.sql`
7. `supabase/shared_item_stock.sql`
8. For the current login-bypassed development app only, apply
   `supabase/item_modifiers_access_development.sql` and the existing
   `supabase/correct_issued_order_development.sql` grants/policies as needed.

The modifier migration adds `item_modifiers` and `order_items.modifiers`, and
replaces checkout so stock deduction, authoritative extra pricing, order total,
and receipt snapshots commit atomically. Extra portions are counted independently
from the dish quantity: two rice dishes plus one meat portion charges
`2 × rice price + 1 × meat portion price`; selecting two meat portions charges
both, whether they are for one dish or split between dishes. The cart's `+`/`−`
controls change dish quantity only; the bill now has separate `− / +` controls
for each selected extra, so portions can be adjusted without changing the number
of dishes. Reapply the updated `item_modifiers.sql`, `correct_issued_order.sql`, and
`offline_order_sync.sql` scripts to use this calculation for online checkout,
bill corrections, and queued offline bills. Existing receipts remain readable;
their older per-dish modifier counts are recognized for reprints/corrections.
The current app's Admin PIN is only a
UI gate; anonymous development grants are unsafe for a public production app.
Use authenticated staff authorization/RLS before deployment. These SQL files
are local instructions; they have not been run against the live Supabase project.

### Shared packet/box stock

`supabase/shared_item_stock.sql` lets multiple sale products consume one base
inventory balance. Keep `Cigarette - Single` as the directly tracked base item,
then create `Cigarette - Packet` with **Sell from another item's stock** enabled,
select the single item, and enter `20` base units per sale. One packet sale then
deducts 20 singles while one single sale deducts 1. Supplier purchases can use
the nested conversion `carton × packets inside × singles per packet`; only the
final single quantity is added to stock. Corrections and explicitly restocked
voids use the saved base-stock snapshot, so later conversion changes do not
alter old receipts.

### Offline checkout and sync

The POS caches the last successfully loaded categories, available items and
modifiers on the tablet. If checkout fails because of a network/connection
error, it saves the bill and receipt snapshot in a local SharedPreferences
outbox, prints locally when a printer is connected, and shows a `LOCAL-…`
receipt number with a pending-sync indicator. The top-bar pending-bills action
lets staff review/print queued receipts and retry sync. The app retries on
startup and periodically while it remains open. A stable client UUID makes a
retry safe when the server committed an order but the response was lost.

Before using this build, apply `supabase/offline_order_sync.sql` after
`item_modifiers.sql`. It adds `orders.client_order_id` and an idempotent
`checkout_order` RPC overload while preserving the existing RPC signature.
The migration is local only; it has not been applied to Supabase. Until it is
applied, online checkout works only if the old RPC is still present, but offline
queued bills cannot sync.

This is a single-tablet offline outbox, not branch-aware inventory replication.
Tracked stock is checked again by Supabase during sync; if another sale used the
remaining stock while this tablet was offline, the queued order stays pending
for staff review rather than forcing inventory below zero. The server also
validates current menu prices and modifiers, so changing/removing those while a
bill is queued may require resolving the queued bill before it can sync. First
load the menu while online so there is a local catalog cache. Do not clear app
storage while there are pending bills. Offline orders are not yet included in
cloud Order History or shared with another device until sync succeeds.

### Demo stock-adjustment audit data

For a demo database, first add the tracked sample menu with
`supabase/sample_data.sql`, then apply `supabase/sample_stock_audit_data.sql`.
It adds five clearly marked, dated stock-adjustment examples to the shared
audit log. This demo seed does not change on-hand inventory and must not be run
on live operational data. Re-running it does not duplicate the sample rows.
The SQL file includes a cleanup statement for only those fixed demo IDs.
