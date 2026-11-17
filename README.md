# Thalarana POS

Android tablet point-of-sale app for a Rice & Koththu restaurant.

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

The RPC accepts `p_payment_method`, `p_items`, and `p_order_type` (defaults to
`takeaway`). It locks items in UUID order, validates all lines and current prices,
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

```text
lib/
  core/       # shared config, theme, reusable widgets
  features/
    auth/     # staff authentication
    pos/      # tablet order entry
    orders/   # active and historical orders
    printer/  # Bluetooth receipt printing
```
