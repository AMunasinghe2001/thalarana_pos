# Thalarana POS — project memory

Last updated: 2026-11-17 (Asia/Colombo).

## Working agreement

Read this file before project work and update it after each task that changes the workspace, following the parent AGENTS.md. This is an agent-maintained record, not a filesystem watcher: manual edits and changes by tools that ignore AGENTS.md are not captured automatically. Never store credentials here.

## Project

- Flutter restaurant POS for Thalarana Rice & Koththu; intended device is an Android tablet. Windows platform files are also present.
- Feature folders: auth, pos, orders, printer; shared configuration/theme under core.
- Dependencies: supabase_flutter, flutter_bloc, blue_thermal_printer, esc_pos_utils, shared_preferences.
- Git initialized with initial commit 3f40148 on main. Current workspace contains further uncommitted changes; preserve them.

## Implemented

- Supabase initializes in lib/main.dart; saved session selects sign-in or POS page at startup.
- Auth UI: cream/orange/dark-green tablet layout, vector food illustration, sign-in, create-account mode with password confirmation, email confirmation messaging, password reset email request.
- Account creation returns to sign-in; an immediate registration session is signed out to preserve this workflow.
- POS: category filters, search, menu grid, cart quantity/remove controls, subtotal/total and payment method selector.
- Repositories read categories/items and call checkout_order RPC.
- supabase/checkout_order.sql defines atomic order/header line insertion and returns order_number. Deployment to remote Supabase is not confirmed.
- Printer service lists paired Bluetooth devices and formats 80 mm ESC/POS receipts with cut command; checkout attempts printing after order creation.

## Supabase configuration — actual current behavior

- Project URL is configured in lib/core/config/supabase_config.dart: https://pouffxheivnbzbguqdkv.supabase.co.
- Public key uses String.fromEnvironment('SUPABASE_ANON_KEY'), supplied via --dart-define at build/run time.
- .env.example exists; no .env file or dotenv loader exists. Flutter does not read .env.example automatically.
- No actual key or live connection verification was inspected. Do not claim the connection works merely because initialization code exists.
- .gitignore excludes .env and .env.* except .env.example.
- Use a public/publishable or anon key in the client; never use a service_role key.

## Database schema supplied by user

- categories: id uuid, name text, created_at timestamptz.
- items: id uuid, category_id uuid, name text, price decimal(10,2), is_available boolean, created_at timestamptz.
- orders: id uuid, order_number serial, total_amount decimal(10,2), payment_method text, status text, created_at timestamptz.
- order_items: id uuid, order_id uuid, item_id uuid, quantity int, unit_price decimal(10,2), subtotal decimal(10,2).

## Verification and remaining work

- Last flutter analyze after account registration changes: no issues found.
- Actual sign-in, registration, database checkout and physical Xprinter output have not been verified in this session.
- Supabase registration settings, RLS policies and RPC permissions must match the intended staff access model; not remotely inspected.
- Password reset currently sends an email; an in-app recovery/password update flow is not implemented.
- Bluetooth runtime permissions, Android pairing flow and modern Android plugin compatibility still require device validation.
- Checkout RPC currently accepts client unit prices; server validation/pricing, retry idempotency and durable receipt reprint handling need further work before production use.
- Existing generated widget test predates the auth/menu UI and needs updating before relying on it.

## Latest update

- Added this memory record and parent AGENTS.md instructions so future agent changes include a memory update.
- Inspected Supabase initialization and confirmed it uses compile-time configuration, not a .env loader. No credentials changed.
