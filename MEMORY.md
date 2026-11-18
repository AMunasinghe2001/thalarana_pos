# Thalarana POS — project memory

Last updated: 2026-11-18 (Asia/Colombo).

## Working agreement

Read this file before project work and update it after each task that changes the workspace, following the parent AGENTS.md. This is an agent-maintained record, not a filesystem watcher: manual edits and changes by tools that ignore AGENTS.md are not captured automatically. Never store credentials here.

## Project

- Flutter restaurant POS for Thalarana Rice & Koththu; intended device is an Android tablet. Windows platform files are also present.
- Feature folders: auth, pos, orders, printer; shared configuration/theme under core.
- Dependencies: supabase_flutter, flutter_bloc, blue_thermal_printer, esc_pos_utils, shared_preferences, flutter_dotenv, uuid.
- Git initialized with initial commit 3f40148 on main. Current workspace contains further uncommitted changes; preserve them.

## Implemented

- Supabase initializes in lib/main.dart. Startup temporarily opens PosPage directly, bypassing login/registration at the user's request. Auth screens remain available in source for restoring the login gate later.
- Auth UI: cream/orange/dark-green tablet layout, vector food illustration, sign-in, create-account mode with password confirmation, email confirmation messaging, password reset email request.
- Account creation returns to sign-in; an immediate registration session is signed out to preserve this workflow.
- POS: category filters, search, menu grid, cart quantity/remove controls, subtotal/total, payment method and Takeaway/Dining/Party selector. CartCubit owns immutable cart/order-type state and totals in integer cents.
- Ordering UI uses the existing dark/green design: at 1200+ logical pixels categories/menu/bill appear side by side; 950–1199 uses a category drawer with menu/bill side by side; below 950 uses Menu/Bill tabs and a category drawer. Below 600 toolbar actions use a popup menu. Icons come from persisted categories.icon_key using CategoryIcons catalog, not category-name matching. Items inherit category icons; schema has no photo field.
- Cart supports validated fixed-rupee discount; UI can convert percentages to a fixed amount at the current subtotal, rounded to cents. Discount clamps when subtotal falls and resets on clear. Updated checkout SQL adds orders.discount_amount, accepts p_discount_amount, validates bounds, stores net total, retains gross order-item subtotals. Receipts show subtotal/discount/net total. SQL requires reapplication; not remotely executed.
- Repositories read categories/items and call checkout_order RPC.
- supabase/checkout_order.sql is an atomic migration adding orders.order_type and nullable items.stock_quantity, replacing the old RPC with locked stock validation/deduction, current-menu-price validation and transactional order/line writes. Returns order_number; remote deployment is not confirmed.
- NULL stock is untracked; zero is sold out; low-stock threshold is 5. UI blocks quantities above cached stock, server validates authoritative stock. Menu refreshes after checkout success/failure. Existing cart lines stay intact on failure; remove/re-add to use refreshed price/stock.
- Printer service lists paired Bluetooth devices and formats 80 mm ESC/POS receipts with cut command; checkout attempts printing after order creation.
- Admin Home's Inventory & Menu entry opens a tablet-friendly inventory page with search, stock/status labels, category creation, menu-item creation with optional tracked opening stock, and Add stock dialogs. All items (including unavailable ones) are listed. POS reloads on return from Admin.
- Inventory now shares AppTheme.pos with the ordering UI: dark/green panels, category sidebar on wide tablets (chips on narrower screens), total/tracked/low/sold-out summary cards, stock filters, category-aware search and aligned price/stock/action rows. Inventory creation/receipt dialogs explicitly use the same dark theme.
- supabase/inventory.sql adds SECURITY INVOKER add_item_stock RPC: positive integer receipts increment tracked stock under row lock; NULL/untracked items are rejected, tracked zero-stock items can be replenished. Missing/denied items raise errors. Run after checkout_order.sql; remote application not confirmed. Existing RLS/privileges remain required.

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

- categories: id uuid, name text, created_at timestamptz; category_icons.sql adds icon_key text not null default food.
- items: id uuid, category_id uuid, name text, price decimal(10,2), is_available boolean, created_at timestamptz.
- orders: id uuid, order_number serial, total_amount decimal(10,2), payment_method text, status text, created_at timestamptz. Prepared migration adds order_type text default takeaway.
- order_items: id uuid, order_id uuid, item_id uuid, quantity int, unit_price decimal(10,2), subtotal decimal(10,2). Updated checkout_order.sql/order_history.sql add item_name text and line_position integer for future receipt snapshots.

## Verification and remaining work

- Last flutter analyze after order-type/stock implementation: no issues. Two focused CartCubit stock/order-type/money tests pass. SQL concurrency and rollback require a database test; no SQL admin tool or psql/Supabase CLI was available.
- Actual sign-in, registration, database checkout and physical Xprinter output have not been verified in this session.
- Supabase registration settings, RLS policies and RPC permissions must match the intended staff access model; not remotely inspected.
- Password reset currently sends an email; an in-app recovery/password update flow is not implemented.
- Bluetooth runtime permissions, Android pairing flow and modern Android plugin compatibility still require device validation.
- Updated RPC validates client prices against authoritative menu prices and persists server prices. Retry idempotency and durable receipt reprint handling still need further work before production use.
- Root widget test now verifies navigation/cutout safe areas in both orientations without requiring a live backend. Optional repository/home injection supports full-page offline layout tests.

## Latest update

- POS navbar cleanup checks: flutter analyze --no-pub has no issues; all 39 POS/tablet/Admin Home tests pass. Tests assert no Inventory shortcut in wide/portrait/compact menus, adjacent Refresh/Printer controls with working callbacks, and continued Admin Home inventory routing. Empty-menu hint and README now direct staff through Admin.
- Admin Home now opens after POS Admin PIN verification. Three responsive dark/green section cards open independent Sales & Accounts, Order History and Inventory & Menu pages; Back returns to Home and Back to POS ends the visit. Removed the nested Order History shortcut from Accounts. Inventory is now reachable only from Admin Home: removed both POS toolbar/compact overflow shortcuts and their callback/import. Refresh and Printer setup are adjacent. Cash Drawer stays accessible without PIN. Returning from the admin visit refreshes the POS menu so inventory changes are reflected. No persistent unlocked flag or backend/auth changes.
- Admin Home tests pass at 1280×800, 800×1280, 960×600 and 600×480 with 130% text, including all card routes/back navigation and PIN re-entry/cancellation. All 16 focused home/PIN/POS/date tests passed. README updated; physical Android validation remains pending.
- Future calendars: user wants future months/years visible with grey disabled days, not hidden. PosDatePickerDialog now separates displayLastDate (ten years beyond its selection limit) from lastDate; month/year browsing can show future calendars without changing the selected date. Day taps and manual input still enforce lastDate=today for business screens. Accounts/History range calendars use BusinessDate.calendarEnd plus selectableRangeDay to show future months but disallow future endpoints, including typed input. Initial selected ranges clamp to today. Outer report Next-period/day controls still stop at the current period; no SQL changes.
- Latest calendar checks: flutter analyze --no-pub has no issues; all 12 focused picker/Accounts/History tests pass, covering browsing a future month with disabled days, unchanged selection/manual input bounds, future range predicates and current-year range opening.
- Future-date checks: flutter analyze --no-pub reports no issues. 19 focused calendar/history/daily-summary tests pass, including Accounts future limits/next controls and current-year custom-range opening. README updated.
- Android tablet layout: app-wide left/right/bottom SafeArea; Android orientation remains unlocked and the existing activity configChanges/adjustResize are retained. POS sidebar breakpoint now reserves useful menu width on 960/1024px landscape tablets. HeightSafePanel scrolls menu/bill when keyboard or short windows reduce space; menu card heights respect text scaling, large totals fit their bounds, empty cart content can scroll. Search text is restored when layout changes; cart/discount/payment state stays in the existing page/Cubit.
- Inventory and Order History now use CustomScrollView with lazy SliverList content, so headers/filters scroll away on short screens rather than overflowing above a fixed list. Inventory sidebar itself scrolls, item rows use the compact layout below 1200px, and search/filter state survives rotation. PIN/discount/finance dialogs have scrollable content and flexible titles; no financial/database/permission behavior was changed.
- Tablet verification covers 600×960, 960×600, 800×1280, 1280×800, 1024×600 and a 600×480 window at 130% text, 280px keyboard insets, rotation, long names, larger amounts, empty/loading/error states, checkout hit-testing and typed form preservation. Full-page Accounts/Cash Drawer/History plus item/category/stock/PIN/finance/printer/receipt dialogs are exercised with offline repositories. Real-font widget previews at build/tablet-landscape.png and build/tablet-portrait-{menu,bill}.png were visually inspected; physical Android testing is not confirmed. README documents the adaptive behavior.
- Android debug APK build attempted but blocked because this machine has no Android SDK; flutter devices lists only Windows/Chrome/Edge. Backend/physical Bluetooth behavior was not tested for this layout task.
- Final tablet checks: flutter analyze --no-pub reports no issues; complete flutter test --no-pub --concurrency=1 suite passes all 104 tests. An earlier test process exhausted host memory; the final serial run completed successfully. The obsolete starter test was replaced by a root safe-area test.
- Corrected calendar hover implementation after user feedback: hover must animate rather than disappear. Four single-date picker call sites now use shared showPosDatePicker/PosDatePickerDialog with a label-sized, 12px rounded month/year TextButton, green hover/pressed/focus feedback, 180ms button/chevron transitions. Removed the calendar-wide transparent hover/NoSplash overrides. Date-range pickers keep the shared palette and standard controls. Single-date calendar includes bounded month navigation, Flutter YearPicker, localized weekday/day labels, selected/today indicators, manual date entry, cancel/OK and outside-click dismissal; no SQL changes.
- Calendar verification: flutter analyze --no-pub reports no issues; 18 focused calendar/history/daily-summary tests pass. Tests cover hover styling plus year/day selection, 360px layout, leap-day bounds, manual entry and outside dismissal. Widget-test hover preview inspected at build/calendar-hover.png (test font placeholders); actual Windows/Android appearance remains unverified.
- Order History date controls now match Business Overview: Today/This week/This month/This year presets, previous/next period arrows, calendar Choose day/week/month/year and custom/Edit range. Weeks are Monday–Sunday; month/year selection uses any date in that period. Future period stepping is prevented; custom range supports full current periods crossing today's boundary.
- Existing search/type selections are preserved while dates change; list pagination resets via Cubit load. No SQL/schema/receipt changes.
- flutter analyze --no-pub: no issues. Nine history tests pass, including period bounds, previous/next month, preserved search, calendar/custom picker opening and cancellation, Today reset, historical printing and responsive receipt UI. README updated.
