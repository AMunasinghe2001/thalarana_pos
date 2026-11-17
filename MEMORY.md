# Thalarana POS — project memory

Last updated: 2026-11-17 (Asia/Colombo).

## Working agreement

Read this file before project work and update it after each task that changes the workspace, following the parent AGENTS.md. This is an agent-maintained record, not a filesystem watcher: manual edits and changes by tools that ignore AGENTS.md are not captured automatically. Never store credentials here.

## Project

- Flutter restaurant POS for Thalarana Rice & Koththu; intended device is an Android tablet. Windows platform files are also present.
- Feature folders: auth, pos, orders, printer; shared configuration/theme under core.
- Dependencies: supabase_flutter, flutter_bloc, blue_thermal_printer, esc_pos_utils, shared_preferences, flutter_dotenv.
- Git initialized with initial commit 3f40148 on main. Current workspace contains further uncommitted changes; preserve them.

## Implemented

- Supabase initializes in lib/main.dart. Startup temporarily opens PosPage directly, bypassing login/registration at the user's request. Auth screens remain available in source for restoring the login gate later.
- Auth UI: cream/orange/dark-green tablet layout, vector food illustration, sign-in, create-account mode with password confirmation, email confirmation messaging, password reset email request.
- Account creation returns to sign-in; an immediate registration session is signed out to preserve this workflow.
- POS: category filters, search, menu grid, cart quantity/remove controls, subtotal/total, payment method and Takeaway/Dining/Party selector. CartCubit owns immutable cart/order-type state and totals in integer cents.
- Repositories read categories/items and call checkout_order RPC.
- supabase/checkout_order.sql is an atomic migration adding orders.order_type and nullable items.stock_quantity, replacing the old RPC with locked stock validation/deduction, current-menu-price validation and transactional order/line writes. Returns order_number; remote deployment is not confirmed.
- NULL stock is untracked; zero is sold out; low-stock threshold is 5. UI blocks quantities above cached stock, server validates authoritative stock. Menu refreshes after checkout success/failure. Existing cart lines stay intact on failure; remove/re-add to use refreshed price/stock.
- Printer service lists paired Bluetooth devices and formats 80 mm ESC/POS receipts with cut command; checkout attempts printing after order creation.
- Inventory toolbar entry opens a tablet-friendly inventory page with search, stock/status labels, category creation, menu-item creation with optional tracked opening stock, and Add stock dialogs. All items (including unavailable ones) are listed. POS reloads on return.
- supabase/inventory.sql adds SECURITY INVOKER add_item_stock RPC: positive integer receipts atomically increment current stock, NULL becomes tracked on first receipt, missing/denied items raise errors. Run after checkout_order.sql; remote application not confirmed. Existing RLS/privileges remain required.

## Supabase configuration — actual current behavior

- main.dart loads the root .env asset with flutter_dotenv before Supabase.initialize.
- SUPABASE_URL and SUPABASE_ANON_KEY come from dotenv.env. The obsolete compile-time SupabaseConfig file was removed.
- .env exists locally with the project URL and the user-supplied publishable key. .env.example retains placeholders; never copy the actual key into memory or tracked source.
- Startup rejects missing values and the placeholder key. Restart after changing .env.
- .env is bundled into the app; it must contain only public client configuration, not server secrets. Fresh checkouts and CI must create .env before building.
- Read-only categories REST request using the configured publishable key returned HTTP 200. This verifies endpoint/key access, not authenticated checkout or persistence.
- .gitignore excludes .env and .env.* except .env.example.
- Use a public/publishable or anon key in the client; never use a service_role key.

## Database schema supplied by user

- categories: id uuid, name text, created_at timestamptz.
- items: id uuid, category_id uuid, name text, price decimal(10,2), is_available boolean, created_at timestamptz.
- orders: id uuid, order_number serial, total_amount decimal(10,2), payment_method text, status text, created_at timestamptz. Prepared migration adds order_type text default takeaway.
- order_items: id uuid, order_id uuid, item_id uuid, quantity int, unit_price decimal(10,2), subtotal decimal(10,2).

## Verification and remaining work

- Last flutter analyze after order-type/stock implementation: no issues. Two focused CartCubit stock/order-type/money tests pass. SQL concurrency and rollback require a database test; no SQL admin tool or psql/Supabase CLI was available.
- Actual sign-in, registration, database checkout and physical Xprinter output have not been verified in this session.
- Supabase registration settings, RLS policies and RPC permissions must match the intended staff access model; not remotely inspected.
- Password reset currently sends an email; an in-app recovery/password update flow is not implemented.
- Bluetooth runtime permissions, Android pairing flow and modern Android plugin compatibility still require device validation.
- Updated RPC validates client prices against authoritative menu prices and persists server prices. Retry idempotency and durable receipt reprint handling still need further work before production use.
- Existing generated widget test predates the auth/menu UI and needs updating before relying on it.

## Latest update

- Added sample_data.sql and matching sample_menu.json/seed_sample_menu.ps1: 7 categories, 26 items with illustrative LKR prices, untracked cooked meals and tracked drinks/short eats/desserts/cigarettes. Low and zero stock examples included. Existing matching prices/stock are preserved on rerun; no demo sales inserted.
- Attempted authorized REST seeding using local publishable configuration. Initial reads returned no visible categories/items; first category INSERT failed HTTP 401. No successful inserts confirmed; remote seed was not applied. Run sample_data.sql via SQL Editor after schema migrations. No access policies changed.
- Last code validation remains flutter analyze clean and two cart tests passing from inventory implementation. This task adds seed/docs only; dataset consistency checked separately.
