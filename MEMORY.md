# Thalarana POS — project memory

Last updated: 2026-12-03 (Asia/Colombo).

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

- Dashboard Action needed alerts now distinguish a missing cash shift from a negative expected balance, count pending handovers from the same local fulfillment entries plus unissued unpaid-bill batches shown in POS, count only expiring GRN lines with remaining linked FIFO batch stock, and label expiry with the configured lookahead. Failed alert queries show Unavailable and a warning instead of zero; stock cost/retail now come from one valuation RPC result. Added shared pending-count and dashboard helpers plus four focused tests. `flutter analyze` and the new helper/dashboard panel tests passed (7 tests). No remote SQL changes were made or runtime Supabase results verified. Local handovers remain device-specific; GRN expiry accuracy depends on linked supplier price batches.

- Fixed the checkout stock comparison in both `supabase/item_modifiers.sql` and `supabase/offline_order_sync.sql`: tracked stock is insufficient only when remaining quantity is **less than** the aggregate ordered quantity. The previous `<>` comparison rejected a one-unit Cigarette sale with 100 units in stock, so checkout aborted before receipt printing. Added the repeatable, function-only `supabase/fix_checkout_stock_comparison.sql` migration for existing Supabase installs and documented the required SQL Editor step in README. It has **not** been applied to the live Supabase project; the publishable client key cannot deploy SQL. The screenshot shows COM4 reported connected, but physical test-print/receipt output remains unverified.
- Verified in isolated PGlite: reproduced the false stock error, applied the migration, sold 1 of 100 units (99 remain), rejected an oversell of 100 without changing stock, and re-ran the migration successfully. `flutter analyze --no-pub` reports no issues. No live order was placed during this check.

- Windows Bluetooth receipt printing now supports outgoing SPP serial COM ports via `serial_port_win32` while retaining the Android `blue_thermal_printer` path. Printer setup lists only outgoing Bluetooth COM ports, shows the connected port, and offers a test receipt without saving an order; receipts and drawer pulses use the same Windows transport. Connection is per app session. README documents pairing and selection.
- This PC pairs `Printer001` to outgoing COM4. COM4 opened successfully and accepted 52 ESC/POS test bytes from PowerShell; actual paper output was not observed. `flutter analyze --no-pub` found no issues, `flutter build windows --debug` succeeded, and the focused printer popup tablet test passed. The broader `tablet_admin_layout_test.dart` run had unrelated receipt/accounts overflow failures; no live POS receipt, cut, drawer, Android Bluetooth, or physical print confirmation yet.

- Added in-place correction for the most recently issued bill before New order: POS keeps its lines and receipt number on screen after saving, freezes changes until Admin PIN · Correct bill succeeds, then permits item/quantity/discount/payment/service edits and Save corrected bill. New order clears the local bill after confirmation; corrections keep the same receipt number. Unconnected printer does not block database saving; connected printer still prints the current saved receipt. Receipt fetching failure blocks correction with a visible message.
- Added `correct_issued_order` security-invoker SQL migration plus `order_corrections` audit table and a separate explicitly development-only anonymous-access script for the current login-bypassed setup. RPC locks the completed order and affected menu items, validates authoritative price/availability/stock/discount, restores old stock and deducts new stock, replaces lines, updates total/type/payment, and records the previous receipt in one transaction. Migration is local only, **not applied to Supabase**. The local PIN is a UI gate and cannot secure a public-key RPC; production requires staff authentication/RLS instead of the development grants. README has application order and test flow.
- Verification: PGlite local transaction test passed for Rice → Koththu replacement: same number, stock restore/deduct, corrected total, previous-receipt audit and insufficient-stock rollback. `flutter analyze --no-pub` reports no issues. All 41 focused POS layout, issued-bill state, tablet and Admin PIN tests pass. No live Supabase write, printer or Android tablet validation; apply SQL before testing persistence.
- Centered the Admin sidebar brand group: its logo, THALARANA heading and ADMIN WORKSPACE caption now align to the sidebar's horizontal center. Navigation remains in place. flutter analyze --no-pub has no issues; 8 Admin Home layout/navigation tests passed. No backend or asset changes.
- Admin PIN eye control now reveals only while pointer/touch is held; pointer release, cancellation or mouse exit immediately re-masks the field. Removed the IconButton hover tooltip that was clipped beside the dialog. A semantic "Hold to show PIN" label remains for accessibility, and the existing button shape/green feedback remains. No permanent toggle or change to PIN verification; input and cursor are preserved during temporary reveal.
- Focused PIN tests cover hold/release, cancelled press, tap not latching visibility, rejected-PIN clearing, reopening masked, lockout-disabled peek and Admin navigation. All 14 focused PIN/Admin Home tests pass; flutter analyze --no-pub has no issues. README updated; physical device behavior remains unverified.
- Refined AdminPasscodeDialog with a 56px restaurant logo/title/subtitle header, consistent padding, rounded dark PIN field, green focus/cursor, shield helper and 48px action buttons. Balanced 56px lock/eye icon areas keep tabular, spaced digits centered horizontally and vertically; the standard bullet masks input. A labeled semantic field and hold-to-reveal accessibility label accompany the eye control. Dialog content uses the existing scrollable AlertDialog without a nested scroll view, accommodating small tablet/keyboard layouts.
- PIN is masked initially and on every new opening. Temporary reveal preserves controller text (including leading zeroes), selection and input focus; rejected submissions clear and re-mask it. The eye button disables during cooldown. Existing numeric/four-digit restrictions, Enter submit, cancel/outside dismissal, shared lockout and navigation gate are preserved. No auth/database/configuration changes; README updated.
- Checks: flutter analyze --no-pub reports no issues; 15 focused tests passed (6 PIN/verifier, 8 Admin Home/PIN routing, 1 landscape-keyboard/portrait-rotation popup). Extended PIN integration tests cover show/hide, preserved partial entry/selection/focus, rejected-entry remasking, default masking on reopening and disabled visibility while locked. Inspected real-font popup previews at build/pin-visible.png and build/pin-hidden.png; switched the masking glyph to the standard bullet after the preview font lacked the previous solid-circle glyph. Temporary preview test removed. Actual Android hardware behavior remains unverified.
- Added the user's supplied restaurant logo unchanged as assets/branding/thalarana_logo.jpg (matched visually to the attachment; source and bundled file hashes agree). Registered the local asset and introduced shared RestaurantLogo with circular viewport cropping of the photograph's outer margins, bounded decode sizing and an accessible image label. No image generation/redrawing or new dependencies.
- Logo now appears in the POS toolbar (40px), wide Admin sidebar (96px), compact Admin header (36px), Admin PIN dialog (44px) and sign-in/register shared header (60px). Long toolbar titles use flexible single-line ellipsis; existing dark-green/cream/orange theme, menu category symbols, access rules and financial/printing logic remain intact. Login remains bypassed as previously requested. Restart the app to bundle the new asset.
- Verification: flutter pub get completed and flutter analyze --no-pub reports no issues. All 48 focused Admin Home/PIN/POS/tablet tests passed, including portrait/landscape, 130% text, keyboard insets and rotation. Inspected real-font widget previews at build/logo-pos.png and build/logo-admin.png; temporary preview test removed after capture. Physical Android and printer validation remain unverified; no backend changes.
- Inventory & Menu now switches inside the shared Admin shell alongside Dashboard, Income & Expenses and Order History; it no longer pushes a separate inventory route in normal navigation. One AppBar/Scaffold remains, with the active-section title and inventory-specific refresh. Inventory loads lazily on first opening and retains its search/category/stock filters across section changes and rotation. Existing injected route builders remain available for compatibility tests.
- Admin navigation stays left at 1100+ logical px. Embedded inventory places its category panel on the right when its own content width is at least 950px; narrower content uses horizontal category chips, with wrapping Admin navigation above the scrollable content. Category creation/icon editing, new-item forms, tracked-only stock additions and load/retry behavior retain their existing callbacks/repositories. Standalone InventoryPage still supports its original layout. README updated; no SQL/backend writes or new dependencies.
- Verification: flutter analyze --no-pub reports no issues. All 26 focused tests pass: 3 embedded inventory shell tests, 3 inventory workspace tests, 3 embedded history shell tests, 8 Admin Home/PIN tests and 9 historical receipt/query tests. Covered right-side category geometry, 1600/960/600px layouts at 130% text, portrait rotation, keyboard navigation, preserved search, lazy loading, active refresh, inventory dialog opening/cancellation and history/reprint regression. Corrected history tests to scroll lazy sliver children into view before asserting. Physical Android/runtime printer validation remains pending.
- Income & Expenses action buttons now both use the same green FilledButton style, inherited rounded shape, shared padding and 180×48 minimum size; Wrap still accommodates narrow tablets and scaled text. Updated existing ledger selectors; both save/void/retry integration tests pass and flutter analyze --no-pub reports no issues. No financial or backend changes.
- Payment mix and Orders by service panels now share the taller panel's natural height in the wide two-column layout (IntrinsicHeight with a stretched Row), removing the external blank gap under the shorter card. Narrow/portrait layouts remain stacked with independent natural heights. No fixed-height clipping or data/SQL changes. Three geometry tests pass for either panel being taller and empty data, including 130% text and rotation to 600px stacked layout; flutter analyze --no-pub reports no issues.
- Dashboard chart now comes before summary cards. BusinessTrendChart separates sales/other-income/expense currency series (left Rs. axis) and completed-order counts (independent right integer axis), with responsive daily/month-year ticks, nearest real-bucket tap/hover/horizontal-drag tooltips, selection markers, point navigation/clear controls and scrollable View full details. Selection survives resizing and resets on report replacement. Existing financial totals and ledger behavior are unchanged.
- TrendPoint now accepts nullable per-bucket order_count so old reporting RPCs show unavailable counts rather than fabricated zeros. Updated business_accounts.sql events/trend aggregation to count each completed order once; added rerunnable function-only supabase/business_report_order_trend.sql for existing installs. User must apply this script in SQL Editor; it has not been run remotely. No tables, roles, permissions or stored rows are changed by this upgrade.
- SQL checked locally with PGlite for Sri Lankan midnight boundaries, daily/monthly count and amount reconciliation, empty/ledger-only buckets, cancelled/void exclusion, 1500-order aggregation, repeated migration and SECURITY INVOKER/RLS. Widget chart tests cover exact selected values, separate units, 130% text/tablet bounds, mouse and touch selection, zero/single/missing-count cases, monthly labels, report replacement, full-details dialog and chart-before-cards ordering. Real-font preview inspected at build/interactive-dashboard.png; physical Android/live Supabase remains unverified. README documents the required SQL step.
- Final chart verification: flutter analyze --no-pub has no issues; 8 chart, 8 dashboard/PIN and 2 ledger tests all pass when run in separate files (18 total). A combined batch exhausted host memory, so final checks were run separately. Live order-series rollout still requires the SQL upgrade above.
- Consolidated duplicate business overviews: Dashboard now contains all key sales/accounting metrics (other/total income added, discounts/average bill retained, payment counts added) and shared BusinessDateControls with historical period arrows/chooser/custom range. Removed the standalone Sales & Accounts overview from user navigation; AccountsPage is a compatibility wrapper opening the ledger in AdminHomePage.
- Income & Expenses now switches in the same AdminHomePage shell, keeping the sidebar (wrapping nav on narrow screens), selected date range, and existing dark/green design. Includes add-income/expense forms, authoritative selected-period ledger totals, latest-entry history with loaded-entry search/type filters, confirmed void preserving audit history, errors/retry, and refresh that updates dashboard totals. Uses existing AccountsRepository/RPCs; no new SQL or credentials. Cash Drawer/PIN/inventory access are unchanged.
- Verification: flutter analyze --no-pub reports no issues. 11 dashboard/date/ledger tests plus 5 focused tablet ledger layout tests pass. Covered income save → dashboard increase, confirmed/cancelled void → audit row retained and balance corrected, failed save → form/idempotency UUID retained, filter/search across rotation, dates/future-disabled behavior and tablet font/keyboard layouts. A larger test batch exhausted host memory; focused groups completed. Real-font ledger previews inspected at build/income-expenses-{1280,800}.png; no live backend writes or Android device validation. README updated.
- Admin Home redesigned as a reference-inspired Admin Dashboard using the existing dark-green/cream/orange palette: left sidebar at 1100+ logical px, wrapping navigation on narrower/portrait tablets, adaptive summary cards, painted income/expense trend chart, payment donut and service breakdown. Sales & Accounts/History/Inventory remain independent routes; PIN entry/return-to-POS behavior and cashier Cash Drawer access are preserved.
- Dashboard loads actual BusinessReport data through AccountsRepository/get_business_report; Today/week/month/year ranges run from period start through Sri Lankan today. No SQL/dependencies/fake production metrics added. Loading/retry/empty states, explicit net-balance meaning, stale-response protection, refresh on section return and selected-period preservation across rotation implemented. Navigation guard releases before network refresh so slow requests do not block opening another section.
- Dashboard verification: flutter analyze --no-pub reports no issues; 18 focused dashboard/PIN/POS tests passed, including report totals, filter/refresh calls, stale responses, error retry/zero state, section routes, PIN re-entry and 130% text layouts at 1280×800, 800×1280, 960×600 and 600×480. Real-font widget previews inspected at build/admin-dashboard-1280.png and build/admin-dashboard-800.png; actual Android/backend runtime remains unverified. README updated.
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
- Admin Order History offers Correct order for complete receipts with item IDs, including older receipts after later orders. It rechecks the Admin PIN and opens a full-screen OrderCorrectionPage built from the same PosWorkspace used for normal billing. The selected receipt preloads a separate CartCubit; category/menu grid, quantity/removal, discount, order type and payment controls work in landscape or portrait Menu/Bill tabs. Current menu prices apply; missing/unavailable items must be removed. The dark-themed, scrollable save confirmation offers Save only or Save & print. Both use atomic correct_issued_order; Save & print fetches the updated persisted receipt before calling the existing printer service. A disconnected/failing printer never undoes the saved correction, and manual reprint remains available in history. Original receipt number/date and later orders stay intact; previous receipt is audited and history/details refresh. Cart stock checks include the original order's already-deducted quantities. POS drops its local issued-bill copy if Admin corrected the same receipt. The development-only SQL grants/policies include tracked-item UPDATE and replacement-line INSERT while sign-in is bypassed.
- Verification: flutter analyze --no-pub no issues; 21 focused correction/history/POS tests passed, including PIN-to-full-screen flow, portrait tabs, original stock allowance, corrected-receipt printing via fake printer, disconnected printer save, dark confirmation and 600x480/130% text layout. Local PGlite SQL test corrected an older bill after a newer bill, verified newer bill untouched, stock restore/deduct, total, audit and insufficient-stock rollback. No remote migration or physical Android/printer validation. The login-bypassed anon development grant remains unsuitable for production; authenticated server authorization is still required.
- Correction leave confirmation now uses the dark POS panel; top Back to POS and Android Back ask before discarding and return directly to root POS. Saving an older bill also returns to POS after reading the persisted receipt back and checking identity, lines, quantities, type, payment, discount and total. A failed/unverifiable save stays visible in the bill panel; an accepted but unverifiable save locks resubmission to avoid duplicate audits. History/details reload and corrected receipts print from the verified read. No remote SQL was applied.
- Local successful order, menu/stock and finance writes publish data-change signals. POS menu, Inventory, Order History and detail, Cash Drawer, and Admin dashboard/ledger reload on relevant events. Open screens poll every 30 seconds for other-device changes and refresh on app resume; admin section switches reload. Manual refresh controls remain. POS/Inventory loads ignore stale responses. Receipt detail now scrolls within keyboard-constrained tablet height. `flutter analyze --no-pub` reports no issues and the full 143-test suite passes serially, including dark leave confirmation, Android Back, direct POS return, receipt verification, auto history refresh and tablet layouts. Read-only remote API inspection failed with a network WebException, so the live Supabase migration/permissions and printer remain unverified.
- Admin Dashboard now requests up to eight top-selling products for the active business-date range and displays ranked horizontal quantity bars, sold counts and sales totals. Added SECURITY INVOKER `get_top_selling_products` migration using saved receipt names and Asia/Colombo date bounds; chart failure is isolated so core dashboard data still loads and displays a migration/read-access hint. Apply `supabase/top_selling_products.sql` after checkout/order-history setup. Analyzer checked after implementation; no widget tests run for this change.
- Added tracked-stock adjustment/wastage for damaged, expired, lost/missing, or other stock. Inventory shows an orange loss action only for items with non-null `stock_quantity`; untracked rice/koththu cannot be adjusted. Dialog collects a positive quantity and optional note, enforces client limits, shows latest adjustment history, and refreshes inventory after save. Repository invokes `adjust_item_stock` and history RPC and publishes the menu sync event.
- Added `supabase/stock_adjustments.sql`: audit table records item/reason/note/quantity/before-and-after/time; SECURITY INVOKER RPC locks tracked item, rejects excess quantity, updates item stock and inserts audit row atomically. History RPC reads latest per item. Added development-only anon policies/grants to `stock_access_development.sql`; migrations are local and not applied to Supabase. Production requires authenticated staff RLS/grants, not public anonymous writes. README now documents migration order, workflow and network retry caveat.
- Verification: `flutter analyze --no-pub` reports no issues. No tests were added/run for this change. No live Supabase migration/permissions or hardware validation.
- Extended stock loss audit usability: Inventory now has a Stock history action opening a responsive, searchable all-items ledger with newest-first pagination and expandable note/reason/time/before-after details. The list refreshes on local menu/stock signals, app resume and polling. SQL now snapshots item_name for stable history labels (backfills existing log rows on applying the updated migration) and adds SECURITY INVOKER list_stock_adjustments with search + pagination. README updated. `flutter analyze --no-pub` and `git diff --check` passed; no tests run. SQL remains local/not deployed.
- Added Admin → Suppliers page using the shared admin sidebar/theme and adaptive supplier-list/detail layout. Supplier profiles include contact/address/notes and active/inactive status. Purchase invoices store itemized goods lines, dates, optional invoice refs/notes; the purchase/payment history shows partial payments, methods and remaining payable per invoice plus aggregate supplier balances. Payments lock their invoice and reject overpayment; SQL writes are SECURITY INVOKER transactional RPCs. Added `suppliers.sql` and explicitly development-only `suppliers_access_development.sql`; not applied remotely. Supplier invoice records do not automatically alter menu stock or cash expense reports: staff receive verified tracked goods separately through Inventory. Flutter analyzer clean; no tests/live DB writes run. README updated.
- Supplier dialog spacing is fixed with visible gaps between inputs. Added rerunnable fixed-ID `supabase/sample_suppliers_data.sql`: three sample suppliers, itemized LKR invoices, partial/full payments, expected payable balances Rs. 34,000 / Rs. 15,500 / Rs. 0; sample inserts do not change stock, sales or expenses. README explains migration/seed order. `flutter analyze --no-pub` and `git diff --check` pass; no tests run.
- Supplier payment now creates its matching `Supplier payment` expense atomically in `record_supplier_payment`; partial payment records only the amount actually paid, on its payment date. Updated `suppliers.sql` backfills prior payments once via a unique `supplier_payment_id` link, and blocks voiding linked ledger expenses separately so supplier balances cannot drift. Accounts history marks these as managed through the supplier profile; payment success text says it was added to Income & Expenses. Sample supplier data now mirrors demo payments into linked demo expenses. README documents migration dependency/order and accounting behavior. SQL remains local, not applied to Supabase; verification is analyzer/diff check only, no tests requested/run.
- Follow-up screenshot showed Freshway Purchase #7 at Rs. 20,100 with the same amount still due, while paid total remained Rs. 50,000; evidence indicates the invoice was recorded but not a payment. Added a visible Pay action to collapsed purchase cards and a short explanation that invoices are payable until paid; tapping Pay records the expense. `dart format` unchanged and `git diff --check` clean; targeted analysis stalled during an already-running Windows Flutter session and was interrupted. No remote database access.
- Suppliers page date filter was revised per the screenshot: shared BusinessDateControls are always visible in the Purchase history section, with Today/week/month/year/custom range, arrows and Choose period. Default is This month; removed the separate All dates/Filter dates gate. The date-bounded SECURITY INVOKER RPC filters by invoice or payment date; paid/outstanding remain lifetime totals. README updated. Migration remains local/not applied. `dart format`, targeted `dart analyze` and `git diff --check` passed; no tests run.
- Supplier detail summary cards now recalculate for the selected report range: invoice count/value for invoice dates in range, total payments dated in range, and current due balances across invoices returned for either invoice/payment activity in range. Added summary date label and four cards (Purchases in period, Invoiced in period, Paid in period, Still due on shown invoices). Purchase list clears during range loads to avoid stale-period totals. README updated. `dart format`, targeted `dart analyze` and `git diff --check` passed; no tests run, Supabase SQL remains un-applied.

- Income & Expenses uses separately managed income/expense categories rather than free-text category entry. `Manage categories` navigates to a dedicated Admin workspace page instead of a popup; a shortcut remains at the top right of Income & Expenses and a nested sidebar entry appears below Income & Expenses. The page preserves add/archive/restore, and archived categories remain in history but are hidden from new forms. Entry dialogs fetch active categories for their type and require a dropdown selection. Category labels remain snapshots on `finance_entries`. The Add income category and Add expense category controls share the same filled style and equal dimensions. Added `supabase/finance_categories.sql` and starter names in `sample_finance_categories.sql`; no new SQL or data changes for the navigation update. `flutter analyze --no-pub` reports no issues; no tests were run.

- Added per-menu-item optional priced extras (e.g. extra cheese/meat portions): Admin Inventory has a manage-add-ons control to create options and hide/show them; POS prompts on item selection, supports multiple portions, displays the chosen extras in cart, computes line/subtotal totals, and combines stock checks across add-on variants. Checkout payload sends option IDs/quantities only; server resolves current names/prices under row locks and stores authoritative snapshots on order_items.modifiers. Thermal receipts, order history/detail, reprints, and issued-order correction carry modifier snapshots and amounts. Correction preserves a hidden extra's historical server snapshot while new extras use current menu price.
- Added local Supabase SQL scripts: item_modifiers.sql (catalog, RLS, resolver and atomic checkout RPC), updated order_history.sql and correct_issued_order.sql, plus explicitly development-only item_modifiers_access_development.sql. README documents apply sequence and anon/Admin PIN limitations. No live Supabase migration was executed.
- Verification: flutter analyze --no-pub reports no issues; git diff --check is clean. Tests and printer/device validation were not run.

- Offline POS: last successful categories/items/modifiers catalog is cached locally; checkout network failures are saved as receipt snapshots in a SharedPreferences outbox, with stable UUID idempotency. Shows local receipt number/pending count, permits local reprint, retries at startup and every 30 seconds, then replaces current POS issued receipt with server receipt number when synced. Stock deductions from pending bills are reflected locally. Requires `supabase/offline_order_sync.sql` after item_modifiers.sql; migration is not applied remotely. Analyzer clean. Limitations: initial catalog must have been cached online, storage must not be cleared, cloud history waits until sync, server revalidates current prices/modifiers/stock and leaves conflicts queued; no branch-aware sync or multi-device offline stock coordination.

- Automatic 30-second refresh now preserves existing POS catalog, inventory, supplier, order history, daily cash summary, order detail, stock adjustment log and admin dashboard data while fetching. First load still shows its loading/error states; later refresh failures keep the last successful data visible. Existing manual refresh controls remain. Added in-flight guards for catalog, inventory, suppliers, admin dashboard, and order detail refreshes. No schema changes. lutter analyze --no-pub reports no issues; git diff --check is clean; no tests run.

- POS cart now itemizes the base menu price separately from each selected extra price (for example, fried rice base plus meat portion), while line total remains the combined amount. Thermal receipts likewise show the base line amount and list each modifier amount separately, avoiding a misleading combined amount alongside separately listed extras. lutter analyze --no-pub and git diff --check pass; no tests run.

- Add-on portion counts are now independent of dish count: CartLine subtotal is base price � dish quantity plus modifier price � selected total extra portions. Cart +/- affects dishes only; customization dialog explains the independent extra count. Checkout, issued-bill correction and offline sync SQL updated to use that formula. Receipt/order detail reprints also preserve legacy per-dish modifier counts by inferring old line totals, and correction converts old counts to the new representation. README lists the updated scripts to reapply. lutter analyze --no-pub clean; git diff --check clean; no tests run and SQL was not applied remotely.

- POS and Admin correction bill lines now have separate minus/plus controls for each selected extra portion. Removing the last portion removes only that extra; dish quantity remains independent, totals recalculate immediately, and matching cart lines merge safely. README documents the bill controls. dart format, targeted dart analyze (no issues), and git diff --check completed; no tests run.

- Added Admin order void workflow from receipt details: reason required, Admin PIN gate, immutable receipt snapshot, status changes to voided (excluded by completed-only sales queries), and optional tracked-stock return only for sealed/resellable goods. Added Admin Home Audit Log combining voids, corrections, stock adjustments and database-triggered item price changes; future stock adjustment/correction/void/price events capture auth.uid when staff authentication exists. Added supabase/void_orders_audit.sql and explicitly development-only anon grants/policies in void_orders_audit_development.sql. README explains migration order, no automatic refund, food stock policy, and that local PIN/anon grants are not production security. dart format, targeted dart analyze (no issues), git diff --check passed; no tests run; SQL not applied remotely or verified against live Supabase.

- Implemented cashier shift open/close in the Cash Drawer screen: opening float, expected cash reconciliation (cash sales less cash expenses/supplier payments plus/minus audited drawer movements), actual count and over/short variance. Blocks opening/closing while offline orders await sync. Manual expense entry now records its payment method; legacy unclassified expenses are excluded from drawer math. Cash printer checkout sends ESC/POS drawer pin 2 when a connected printer is available; manual drawer pulse is also available. Added `supabase/cashier_shifts.sql` and development-only grants/RLS in `cashier_shifts_access_development.sql`; README lists prerequisites and hardware caveats. `flutter analyze --no-pub` clean; SQL has not been applied to Supabase and physical drawer behavior is unverified.

- Cash Drawer open/close and paid-in/out dialogs now scroll within constrained tablet/keyboard space; dialog text controllers are disposed in finally blocks and action buttons can wrap vertically. dart analyze lib/features/accounts/presentation/cash_drawer_page.dart and git diff --check passed. Runtime reproduction on the user's device is still pending; no tests run.

- Follow-up Cash Drawer dialog fix: open/close/movement dialogs now use a BuildContext below the page's AppTheme.pos so showDialog captures the POS dark theme (previously State.context captured the root cream theme). Removed the nested dialog Theme wrapper that could trigger inherited-widget deactivation assertions. Amount Enter submits validated input; dialogs remain scrollable and controller cleanup is in finally blocks. dart analyze lib/features/accounts/presentation/cash_drawer_page.dart and git diff --check passed. Device runtime retest is pending; no tests run.

- Cash Drawer crash follow-up: the Windows log shows TextEditingController use after disposal during dialog dismissal, before the inherited-widget assertion. Open/close and paid-in/out forms now use field-owned controllers and retrieve validated values through FormState.save. Kept the dark POS theme and scrollable form. The focused Flutter widget test passed for Continue on open and close with keyboard inset changes during dismissal and a fake repository. Targeted dart analyze passed. Live Windows and Supabase were not exercised.
- Cash Drawer is now available inside Admin Home's sidebar for shift totals, cash movement controls, physical drawer action, and prior shift tally. The cashier-facing Cash Drawer keeps only the open/close amount actions and necessary status/pending-sync notices; detailed shift figures and drawer controls are hidden. Both views use the same shift repository and data. `flutter analyze --no-pub` and `git diff --check` pass; no runtime/device test run. Remote Supabase/RLS and printer behavior remain unverified.
- Fixed cashier Cash Drawer rendering when the latest shift is closed: it now shows the Open shift action and opening amount form instead of a blank page. Removed Daily sales from the cashier Cash Drawer header and added Daily sales Summary as an embedded page in the Admin sidebar workspace. Manual refresh remains available there. `flutter analyze --no-pub` and `git diff --check` pass; no device/runtime test. Supabase and printer behavior remain unverified.
- Cashier Cash Drawer now opens as a compact modal from POS instead of navigating to a full page. It shows only the open/close action, whose existing amount form records the counted opening or closing cash; the shared admin Cash Drawer and Daily sales sidebar pages remain for detailed review. `flutter analyze --no-pub` and `git diff --check` pass. Runtime on the target tablet and live Supabase were not verified.
- Cashier shift modal now closes after a successful opening or closing amount save. The next shift action appears only when Cash Drawer is opened again from POS; failed saves leave the modal open with the error. Admin shift page still refreshes its details after writes. `flutter analyze --no-pub` and `git diff --check` passed; device/runtime behavior was not tested.
- Removed the redundant Daily sales summary entry and embedded page from Admin navigation. Dashboard Today filtering already exposes net sales, completed orders, payment mix and service type breakdown; Cash drawer remains a separate admin page. Kept the standalone daily-summary implementation and its tests for now, but it has no production navigation path. `dart format` made no changes; `flutter analyze --no-pub` and `git diff --check` passed. No runtime/device verification.
- Admin Cash Drawer now reads and displays recent manual cash paid-in/out movements (amount, reason, timestamp) and earlier shift tallies (opening, expected, actual, variance), with incremental "Show older" controls. Uses existing `cash_drawer_movements`/`cashier_shifts` tables and their existing select policies; no new SQL migration. Cashier modal remains amount-only. README updated to clarify manual drawer movements versus cash expenses/supplier payments. `dart format` and `flutter analyze --no-pub` passed; `git diff --check` passed before final documentation update. No live Supabase/tablet runtime verification or tests run.
- Admin Cash Drawer history now has the shared Today/week/month/year/custom date controls. Movement and shift queries filter on half-open UTC boundaries for Asia/Colombo dates, with incremental loading within the selected range. Cashier/admin opening controls hide after today's shift closes. Added `supabase/cashier_shift_once_per_day.sql`: a database trigger plus partial unique index blocks another opening on the same Sri Lanka business date while preserving preexisting duplicate-day rows. Apply this migration after `cashier_shifts.sql`; it has not been applied remotely. `flutter analyze --no-pub`, the focused Cash Drawer widget test, and `git diff --check` passed. Tablet runtime and live SQL behavior remain unverified.
- Admin Cash paid in/out now offers cash transfer only or a linked Income & Expenses entry with an active category. The new `supabase/cash_drawer_finance_link.sql` RPC saves movement and optional finance entry atomically with a retry ID; shift totals exclude linked cash expenses from the separate expense sum so drawer cash changes once. Linked account entries cannot be voided independently of their drawer movement. History marks linked entries. README documents classification, no-duplicate entry guidance and SQL order. `flutter analyze --no-pub`, focused Cash Drawer widget tests for shift transitions plus linked income/expense, and `git diff --check` passed. SQL was not applied remotely; live accounting and tablet behavior remain unverified.

- Periodic UI refresh now keeps loaded data and empty states visible without transient spinners or progress bars in Order History, Daily Summary, Suppliers, Cash Drawer, Audit Log and Stock Adjustment History. Existing POS catalog, Inventory and Admin Dashboard preservation remains. Auto polling pauses while the app is inactive and resumes on return; manual refresh actions remain. Order History and Daily Summary cubits avoid overlapping background requests. Updated one stale Daily Summary test expectation to its current page title. `flutter analyze --no-pub` and focused Order History, Daily Summary and Cash Drawer tests passed. No tablet or live Supabase runtime verification was performed.

- Fixed a checkout blocker shown as `Item not found or access denied` before printing: stock-only RLS UPDATE policies hide untracked (`stock_quantity IS NULL`) items from `SELECT FOR UPDATE`. Checkout and issued-order correction SQL now read every item normally and lock only tracked items. Added `supabase/fix_untracked_item_checkout.sql` to patch existing installed RPC bodies transactionally, including the earlier incorrect stock comparison, and documented its SQL Editor step in README. `git diff --check` passed. `flutter analyze --no-pub` stalled behind existing Windows Dart processes and was interrupted; no Dart source changed. Migration has not been applied to live Supabase and neither checkout nor printer hardware was runtime verified.
- Follow-up checkout error `42501` on `orders`: added `checkout_access_development.sql` for the current login-bypassed test POS. It adds column grants, receipt sequence usage and RLS policies for order/line inserts and receipt lookup. Local PostgreSQL (PGlite) reproduced the orders RLS error, applied the script twice, and verified a Rs. 2,820 mixed bill with an extra, stock 100 → 98, retry without duplicate, and insufficient-stock rejection. `git diff --check` passed. Live application requires Supabase SQL Editor access. Live checkout and physical printing remain unverified.
- Subsequent correction error `42501: permission denied for function correct_issued_order` is an anon RPC EXECUTE grant issue: the app bypasses sign-in and `correct_issued_order.sql` revokes anon access. The existing development grant script now verifies both required function grants and reloads PostgREST; README states it must run after the function migration. POS and the separate correction screen show a targeted setup message on this exact error. `flutter analyze --no-pub` passed. The SQL was not applied remotely here, so live correction and printing remain unverified. The anon grant is development-only and does not make the local PIN secure at the database layer.

- Cash receipt tender: POS and issued-bill correction now collect cash received for cash payments, validate it against the bill, and calculate change in a dark themed dialog. Cash amount persists in online/offline order data and appears with change in order details and thermal reprints; receipt header is now `Thalarana Restaurant`. Added transactional Supabase wrappers and receipt response in `supabase/cash_tender.sql`, plus development-only anon grants in `supabase/cash_tender_access_development.sql`; README documents migration order. `flutter analyze --no-pub`, `git diff --check`, and 21 focused widget/receipt/correction tests passed. SQL was not applied to live Supabase, and physical printer output was not verified.

- Added Admin > Receipt design with a live preview and local, per-device settings for business name, optional address/phone/header, footer, logo, and restaurant or itemized layout. Checkout and historical reprints share the saved ESC/POS formatter; the bundled logo is sent as raster data when enabled. Existing layout remains the default. No SQL changes. `flutter pub get`, `flutter analyze --no-pub`, `git diff --check`, and 16 focused receipt/history tests passed, including portrait/landscape editor widths and logo byte generation. Physical printer logo/layout output and cross-device setting sync remain unverified; settings are stored only on this device.
- Aligned 80 mm receipt separators with the full ESC/POS line width, itemized NO/ITEM/QTY/PRICE/AMOUNT columns with item amounts, and subtotal through cash/change amounts on a consistent right edge. Zero discount now prints `0.00`. Receipt Design has Connect printer and Print sample actions; the sample uses current unsaved editor choices and a conspicuous NOT A SALE label, without a database write. The preview itemized columns match the printer layout. `flutter analyze --no-pub`, 17 focused receipt/history tests, and `git diff --check` passed. Physical paper alignment and printer connectivity still require an actual test print.
- POS billing now separates saving an order from printing: `Place order` saves without a printer, `Place & print bill` saves then prints the customer receipt, and an issued receipt offers `Print bill` and `Print KOT` independently without creating another sale. The paired actions share one fixed footer row so both remain visible without scrolling the bill panel; only the item list scrolls. Existing cash tender and order correction flows remain. `flutter analyze --no-pub`, 37 focused POS/tablet layout tests including the 1584x892 empty-cart screen, and `git diff --check` passed. Live checkout, physical printer output, and a running tablet/Windows UI were not verified.
- POS startup catalog loading is now cache-first: valid SharedPreferences menu data renders immediately while categories, items, and modifiers refresh concurrently in the background with a 12-second network timeout. A failed refresh preserves the visible cache; first-run/no-cache failures still show the existing error. `dart format` and `git diff --check` passed. `flutter analyze --no-pub` found no errors or warnings in the changed code and one pre-existing info in `pending_orders_dialog.dart` (`unnecessary_underscores`). Startup speed has not yet been runtime-timed on the target device; no tests were run.
- Added Admin Profile & Daily Report Settings (`admin_profile` table, `AdminProfilePage`, HTML report preview & Resend email dispatch) and optional `Enable customer history` toggle (`supabase/customer_history.sql`, `CustomerPhoneDialog` during POS checkout when enabled).
- Added Split Payment support (`SplitPaymentDialog`), Low Stock Alerts (`<= 5` units), Stock Adjustments & Monthly Wastage tracking, GRN Stock Report with PDF export (`ReportsPage`), and enhanced Audit Log date-range filtering. Fixed Admin navbar tab locking when leaving Reports and added `GRN Stock Report` as a navbar sub-item under Reports.
- Added Admin Dashboard `Action needed` summary panel, `Item-wise` & `Category-wise` sales movement analysis, hourly `Today` chart (`6 AM–11 PM`), and `Supplier payment reminders` (`SupplierDueAlertsPanel` with 3-day payment terms, Overdue / Due today / X days left badges, net of payments, returns & applied credits, plus direct navigation to the supplier's purchase history).
- Extended `AdminProfile` & `AdminProfilePage` (`supabase/admin_settings_extended.sql`) with configurable Alerts & Thresholds (`lowStockThreshold`, `expiryWarningDays`, `supplierCreditDays`), POS & Checkout defaults (`defaultOrderType`, `defaultPaymentMethod`, `askCashTender`, `autoPrintKot`), Daily Email Report content toggles (`sendSales`, `sendExpenses`, `sendInventory`), and custom 4-digit `adminPin` wired into `adminPinVerifier`.
- Expanded Admin `ReportsPage` (`lib/features/admin/presentation/reports/`) and Admin sidebar sub-navigation into a full 6-report center with charts, `DataTable` views, KPI summaries, and PDF export: `Sales & Revenue Report`, `Income & Expenses (P&L)`, `Inventory & Stock Valuation`, `Supplier Dues & Purchases`, `Cashier Shifts & Drawer`, and `GRN Stock Report`.
- Replaced the `Daily report` dashboard clone in `AdminHomePage` with a dedicated single-day `DailyReportPanel` (`lib/features/admin/presentation/daily_report_panel.dart`) focused on what came in, what was paid out, realized gross profit via `get_realized_profit_report` (surfacing `N/A` if any lines lack sale-time cost snapshots), net balance, sold items, and single-day PDF export.
# Report presentation settings

- Admin Reports now has a **Report Settings** sub-page (`settings`) alongside
  Sales, P&L, Inventory, Supplier Dues, Cash Drawer and GRN reports.
- `Report Settings` is also a first-class Reports sidebar entry, so selecting
  it now shows `ADMIN · REPORT SETTINGS` and its own active navigation state
  instead of incorrectly highlighting Sales & Revenue.
- Apply `supabase/report_settings.sql` before using the settings page. It adds
  central `admin_profile` preferences for charts, chart placement, logo
  visibility, and custom header/footer text.
- Report settings are intended as the single source of truth for full report
  previews and exported PDFs; keep any new report sub-page aligned with these
  options.
- Every report export, including GRN, now opens a native **Save As** dialog;
  it does not silently save to an application or Downloads folder. Cancelling
  the dialog leaves no PDF file behind.
- Report previews and PDF exports now load the same persisted presentation
  settings: chart visibility/placement, bundled restaurant-logo visibility,
  custom header title/subtitle, and footer note. Finance now uses the shared
  report renderer as well, preventing the former preview/PDF mismatch and the
  duplicated expense-category chart.
- Reports landing now embeds the editable Report Settings panel above the six
  report cards, while the existing settings sidebar route remains available.
  The form and all previews/PDF exports use ReportPresentationSettings for
  database field mapping; saving signals open previews to reload. Chart
  placement labels now describe order in both views (before/after the table).
  `flutter analyze` and the three focused report test files passed.
- Sales report preview and PDF now share framed, aspect-preserving logo
  presentation, KPI cards, and a highlighted total row for the displayed
  top-eight items. Gross sales is derived as net sales plus recorded discounts;
  net sales remains unchanged because the database already deducts discounts.
  Item subtotals are explicitly labeled before bill discounts. The shared PDF
  renderer places after-table charts in the same report flow as the preview.
  GRN preview now includes the damaged and short columns already in its PDF.
  `flutter analyze` and 10 focused report tests passed.
- Report header logos (all standard reports and GRN) now use one cached crop of
  the circular artwork within the portrait JPG, rather than shrinking the
  entire photo into a square. Flutter and PDF share matching 54-unit circular
  badges with white backgrounds, subtle borders, padding, and contain-fit
  artwork; both obey `report_show_logo`. A focused test verifies the square
  crop and off state. `flutter analyze` and 11 report tests passed.
- Fixed a P&L report crash when income and expense entry counts differ:
  `financeLedgerRows` now always emits four cells for both the preview table
  and PDF table. Added a regression test for expense-heavy, income-heavy and
  empty ledgers. Fixed three `setState` callbacks that inadvertently returned
  Futures during dashboard alerts, supplier dues auto-refresh, or report
  settings reload. `flutter analyze` and 10 focused tests passed.
- P&L report now appends two shared table footer rows in the preview and PDF:
  full-period total income versus total expenses, followed by signed net
  Profit/Surplus or Loss/Deficit with green/red highlighting. Voided ledger
  entries are excluded from displayed rows, matching period aggregates.
  Regression tests cover positive and negative net values. `flutter analyze`
  and 13 focused report tests passed.
- P&L ledger now shows date, description and amount on each side in both
  preview and PDF. The aggregate POS sales row is marked as a period total;
  a table note explains that only the 100 latest ledger entries are shown,
  while non-voided totals cover the full selected period. Total and balance
  footer rows were expanded to six columns. `flutter analyze` and 13 focused
  report tests passed.
- Report preview and PDF tables originally used a subtle pale green column
  tint, including the GRN stock report. This was later replaced with zebra
  striping by data row; headers, totals and balance retain distinct colors.
- Follow-up report table fix: `TableCellVerticalAlignment.fill` made every
  preview table row report zero intrinsic height, hiding headings, data and
  footer rows. Removed it from shared report and GRN tables. A
  widget regression test verifies visible ledger data, totals and balance.
  `flutter analyze` and 14 focused report tests passed.
- All report table previews and PDFs now use alternating white and pale green
  data-row backgrounds instead of per-column tinting. Shared PDF tables use
  `rowDecoration`/`oddRowDecoration` so the stripe spans every column; the
  GRN PDF and both shared/legacy preview table widgets follow the same row
  pattern. Header, total and profit/loss colors remain distinct. The widget
  regression test also checks row colors. `flutter analyze` and 14 focused
  report tests passed.
- Inventory & Stock Valuation report now reads the existing typed
  `StockValuationLine` model (`item_name` from the RPC), fixing blank table
  names and `null` chart labels. Preview and PDF share row/chart builders and
  a total footer for quantity, known cost and retail value; a note identifies
  units with unknown cost. The report is labeled a current-stock snapshot,
  and the valuation SQL now includes zero-stock tracked items so sold-out rows
  can appear after that function is applied. Empty stock still shows a zero
  total row. `flutter analyze` and focused report tests passed.
- Costing/profit architecture is implemented locally in
  `supabase/costing_profit_architecture.sql` (apply after supplier stock,
  GRN, price-batch and stock-valuation migrations). It adds nullable
  `items.default_cost`, GRN unit-cost and item cost resolvers, nullable
  `order_items.unit_cost_at_sale`/`unit_price_at_sale` snapshots via a BEFORE
  INSERT trigger, a current tracked-stock valuation RPC, a separate
  non-tracked margin RPC, and a realized-profit RPC that returns NULL when
  any completed sale line lacks a cost or contains modifiers with uncaptured
  ingredient cost. Existing historical lines are not
  backfilled with today's costs. Remote SQL application/runtime validation
  remains outstanding: this workspace has no psql, Supabase CLI or Docker.
- Inventory item editing now accepts optional default/estimated unit cost;
  current tracked-stock report shows unit cost, unit/stock potential profit,
  known cost value and missing-cost units, plus a separate non-tracked
  estimated margin table in both preview and PDF. GRN preview/PDF show
  effective unit cost including FOC units and expected batch retail/profit.
  Sales report preview/PDF show sale-time known cost and realized gross profit
  or N/A for unknown historical/non-tracked cost. Shared report rendering
  gained an extra-table section and optional PDF landscape format. Focused
  costing, valuation and report-table tests pass; `flutter analyze` is clean.
  A serial full `flutter test --concurrency=1` run reached 194 passing tests
  but finished with 15 failures in existing POS/receipt tablet layout tests
  (missing finder elements and viewport overflow); report presentation,
  inventory repository/workspace, supplier purchase, GRN and valuation tests
  were rerun separately and all 17 passed. Default parallel `flutter test`
  exhausted Windows test-runner memory, so serial execution is needed here.
- Supplier Dues & Purchases report now loads paginated purchases, supplier
  payments, direct returns and applied return credits; supports All/Today/
  Last 7 Days/This Month/Custom date ranges, purchase/due date selection,
  supplier filtering, date sorting and a separate payment-history view.
  Filtered purchase rows show Total, Paid, Returns/Credits and current
  Outstanding with a reconciled footer; fully settled purchases remain
  visible as Paid/Settled. Payment history shows date, supplier, invoice,
  method, note, amount and explicitly labeled current invoice balance.
  Shared preview/PDF use identical rows, totals, charts and filters, with
  landscape PDF and horizontally scrollable wide preview tables. The
  dashboard's default unpaid-only alert behavior remains unchanged. P&L
  supplier payment expense linking already exists and was not altered.
  `flutter analyze` and focused supplier/report tests passed. No remote SQL
  changes were required for this report update.
- Supplier report date controls now match the other report pages more closely:
  All Dates, Today, This Week, This Month, This Year, Last 7 Days and Custom;
  a separate date-range row has previous/next period arrows and Choose
  day/week/month/year. Custom range uses the shared dark calendar styling and
  selected single dates use the shared POS date picker. Purchased/payment
  dates stop at today; due dates can be selected into the future. Date field,
  supplier filter, summary, chart and PDF behavior remain linked to the same
  selected range. `flutter analyze` and six focused supplier tests passed.
- Cashier Shifts & Drawer report now separates open, auto-closed uncounted, and
  counted closed shifts; shows cashier ID, honest close status/time, over/short,
  filtered totals and a per-shift cash reconciliation table in both preview
  and PDF. Counted actual/variance exclude uncounted shifts, and the PDF uses
  the same summary as preview. Negative expected cash remains visible with its
  inflow/outflow components rather than being clamped. The new
  `supabase/cashier_shift_report_reconciliation.sql` migration extends the
  existing tally to include split-payment cash, preserves linked-expense
  deduplication, and exposes closed-shift breakdowns. Apply it after the
  cashier shift, finance-link, daily-rollover and split-payment scripts;
  remote application is not verified. Past stored close snapshots are not
  rewritten. `flutter analyze` passed; 12 focused shift/report tests passed.
- GRN Stock Report now searches the full paginated GRN history by number,
  supplier, invoice, PO and date. Preview/PDF share one 12-column line
  formatter with FOC units, saleable estimate, readable quality status,
  consistent blank-field placeholders, cost and batch profit. Linked tracked
  purchase lines are sellable; unlinked legacy purchase lines are classified
  as supplies and excluded from sellable retail/profit, with this inference
  stated in the report. The batch summary separates known purchase cost,
  supply cost, sellable retail/profit, and separate missing purchase cost,
  unit conversion and selling-price counts. Fractional legacy supply lines
  retain known invoice subtotal even without a valid stock-unit conversion.
  Saleable estimate excludes damaged/short/rejected units but retains full
  invoice cost; GRN quality annotations do not themselves adjust recorded
  stock or supplier invoice. Preview scrolls horizontally and PDF uses small
  text on landscape A4. `flutter analyze` and 11 focused GRN/report tests
  passed. A persistent explicit sellable/supply flag and inventory correction
  for quality discrepancies are not present in the current schema.
- Report settings now exist only as an embedded panel at the top of the
  Reports landing page. Removed the redundant Report Settings sidebar entry
  and standalone sub-page; legacy in-app `settings` section selection resolves
  to the Reports landing page. The settings persistence and shared
  preview/PDF configuration were unchanged. `flutter analyze` and five
  focused report settings/table tests passed.
- Historical query completeness: Audit Log now requests Colombo-date,
  category, and search filters from a new `get_business_audit_log_page` RPC,
  then loads 100 events per keyset page. Apply `supabase/audit_log_paged.sql`
  after the existing audit SQL scripts; it has not been applied remotely.
  P&L preview and PDF now fetch every non-voided finance entry for the
  selected period in 500-row pages instead of using the overview RPC's
  100-entry sample. The overview RPC remains limited and explicitly labeled
  as recent on dashboard/accounts screens. Unpaid bill POS/history queries
  now page all matching rows instead of relying on the default PostgREST cap
  or a 500-row limit. `flutter analyze` and focused paging, finance ledger,
  and order-history tests passed. Offset-paged queries may shift if records
  are concurrently inserted during a long fetch; no remote runtime check was
  performed.
- Admin Dashboard Action needed tiles now open filtered views for low/sold-out
  stock, expiry batches, wastage, unpaid bills, cash drawer, voided bills and
  sales/discounts, and pending handovers. Supplier dues navigation remains.
  Failed metrics show Unavailable rather than a false zero. Pending handover
  counts use local fulfillment plus unissued unpaid batches.
- Stock Wastage is a report subpage with date controls, paged adjustments,
  reason/quantity breakdown and matching preview/PDF tables. Known wastage
  cost is estimated using current valuation cost; unknown cost stays N/A
  because adjustment-time cost was not stored. Expiry drill-down uses active
  linked batch remaining quantities. Unpaid-only history adds an all-date
  outstanding total, oldest bill and over-30-days count, with paged loading.
  No new SQL was applied remotely; audit-log paging SQL remains pending.
  Focused dashboard/history/report tests: 29 passed; admin home: 9 passed;
  admin inventory shell and valuation: 4 passed. `flutter analyze --no-pub`
  passed after the report code changes. A stale admin-home test assumed the
  previous date appears exactly twice; it now accepts extra matching context.
- `supabase/sample_yesterday_daily_report.sql` now skips its sample cashier
  shift if any shift already opened for yesterday's Colombo business date,
  matching the one-shift-per-day trigger without changing the existing shift.
  It uses the dated sample income row as a rerun marker to avoid duplicate
  sample orders/payments and takes the cashier ledger advisory lock. The
  previously failing SQL ran inside a transaction, so its inserts rolled back.
  `git diff --check` passed; no local PostgreSQL/psql or remote SQL execution
  was available to validate the script against the live schema.
- Cashier Shifts report now resolves `opened_by` IDs in one
  `get_cashier_shift_names` RPC from Auth user display metadata, then uses
  the same resolved label in preview and PDF. Names take priority; absent
  names show an abbreviated `ID:` label and absent IDs show Unassigned.
  New signups can provide an optional staff name. Apply
  `supabase/cashier_shift_names.sql` after cashier_shifts.sql; it was not
  applied remotely. Existing users without name metadata still show IDs,
  and anonymous/demo shifts with NULL opened_by remain Unassigned.
- Current stock valuation now separates exact linked-GRN cost, estimated
  latest-purchase/default-cost fallback, and unknown units. Apply
  `supabase/stock_valuation_cost_status.sql` after
  costing_profit_architecture.sql; it was not applied remotely. The updated
  RPC returns source-specific quantity/value fields. Before that migration,
  the Flutter report conservatively labels all old resolved cost as
  estimated/source unverified. Preview and PDF share status columns, cost
  notes and KPIs. Unknown costs exclude potential stock profit; sale-time
  cost snapshots are unchanged and have no separate source-status snapshot.
  `flutter analyze --no-pub` passed and 14 focused tests passed. SQL runtime
  validation remains outstanding because no local PostgreSQL was available.
- POS now has a persisted Light / Dark / System appearance control in its top
  bar. Existing installations default to Dark until changed. Main menu, bill,
  category rail, selectors and key POS dialogs inherit one light/dark palette;
  compact top actions use icons/menu entries to fit tablet widths. Modifier
  dialog scrolls on short screens, pending-orders dialog scales to viewport,
  and modifier quantity controls have 44px touch targets. No backend flow or
  SQL changed. `flutter analyze` passed; 58 focused POS, dialog, cash drawer,
  calendar and tablet tests passed, including light/dark viewport coverage
  from 320px compact to desktop. Hardware printing and live Supabase flows
  were not exercised in these widget tests.
- POS popup polish: a shared `PosDialogHeader` and `showPosDialog` now provide
  contextual icon badges, subtitles, accessible X close actions, light/dark
  surfaces, and 220 ms fade/slide/scale transitions (reduced motion uses 1 ms).
  Applied across admin PIN, payments, discounts, modifiers, pending/unpaid
  orders, low stock, printer setup, cash drawer, customer phone, expiry,
  finance/stock forms, and receipt details. Popup lists use bordered tiles;
  menu selection and bill totals use short state animations. Compact receipt
  actions scroll horizontally to prevent keyboard/landscape overflow while
  keeping reprint visible. No business logic or SQL was changed. `flutter
  analyze` passed; 102 focused popup/POS/tablet/order tests passed. Live
  hardware printing and Supabase behavior were not exercised.
- Pending Orders now renders local paid handovers and unpaid-bill batches with
  one card layout: number pill, title, PAID/UNPAID badge, service/time, items,
  and the same Issued action. Emerald and amber status accents adapt to
  light/dark surfaces; compact 320px view stacks details and right-aligned
  action without overflow. `PosDialogTile` now applies its optional accent as
  a subtle surface/border tint. Issuing still calls the existing local store
  or unpaid repository respectively. `flutter analyze` passed; 37 focused
  popup/tablet tests passed, including paid/unpaid issue behavior and both
  themes. No SQL or remote migration changed.
- POS categories rail can now be hidden or restored from a top-bar menu button
  on wide layouts; the menu grid expands with a short size animation. Narrow
  layouts retain the existing drawer. Low-stock alert cards use spacing and
  their own borders without a divider. Pending Orders, Unpaid Bills, Low Stock,
  and offline-bill dialogs use content-aware height caps with internal scrolling
  and compact viewport insets, including 320px screens. No SQL changed. The
  focused POS/dialog/tablet suite passed 59 widget tests.
- Admin workspace now follows the persisted app Light/Dark/System theme, with
  an Appearance menu and animated navigation hide/show button in the top bar.
  Removed forced dark Theme wrappers from admin-linked reports, accounts,
  inventory, supplier, and order-history screens. Dashboard KPI/panel/action
  surfaces, chart grids, supplier reminders, date controls, and key forms use
  theme palette colors; cards, icons, spacing and chart height are more compact.
  Admin preview/insight, supplier/GRN/payment, inventory, and finance dialogs
  use shared animated modal transitions and contextual headers/close actions.
  Existing report queries, cash logic, drill-downs and SQL were unchanged.
  Remaining report cards, inventory/history/supplier surfaces, and account
  dashboard panels now inherit light/dark palette fills and borders. Correction
  dialog tests assert the active theme instead of a forced dark surface.
  `flutter analyze --no-pub` passed; the final admin/report/tablet suite passed
  all 85 tests. Live device visual review remains useful.
- Admin refinement: Receipt Design editor/preview panels, labels, layout
  selector and divider follow the active palette while the paper receipt stays
  printer-like. Audit Log gains embedded edge insets and bordered event cards;
  supplier purchase/return cards clip hover ink to rounded borders. Inventory
  header buttons and category count/edit slots are aligned with 44px touch
  targets. Shared Admin button themes standardize filled/outlined/text/icon
  actions; date presets and range stepper use theme-aware surfaces, selected
  states and short transitions. Order History cards gain borders and its date
  controls use matching colors. Receipt preview tab switching is animated.
  No repository, calculation, or SQL changes. `flutter analyze --no-pub` and
  the focused receipt/date/inventory/admin/history/supplier suite passed.
- Daily Report PDF now uses a dedicated paginated business statement built from
  the same day report/extras snapshot as the screen: KPI grid, income and payout
  breakdowns, supplier payments/returns, cash drawer, voids, and item sales in
  separate zebra-striped tables with totals and page numbers. The operations
  snapshot labels open/closed shift counts and closed-shift actual cash. Report header,
  logo and footer settings are honored. The save-location dialog remains in
  place. Daily item sales now use the fetched item-movement list instead of the
  dashboard's top-eight list (existing RPC caps that list at 200 items).
- Admin date filtering now uses one shared `AdminDateFilterBar` for overview,
  income/expenses, audit, suppliers, order history, cash drawer, and dated
  reports. Presets and Custom range share chip dimensions and styling; the
  period stepper and picker share layout across pages. Same-day ranges show one
  date, multi-day ranges show start and end. Supplier dues retains All dates,
  Last 7 days, and future due-date selection; Order History keeps Unpaid only
  outside the date bar. Existing callbacks still reload/filter page data.
  No SQL changes. `flutter analyze --no-pub` passed; the focused date,
  history, dashboard, ledger, and supplier suite passed all 33 tests, and
  the audit, cash drawer, report preview/settings suite passed all 8 tests.
- The shared Admin date filter bar is now a single compact Wrap: preset chips,
  the date/range stepper, and the date/month picker appear in one 44px-high row
  when width allows, wrapping only at narrower tablet sizes. The stepper and
  picker use matching light/dark panel borders and spacing. Widget tests verify
  equal heights and one-row alignment in both themes at 1600px, with the
  existing 600px responsive checks still passing. `flutter analyze --no-pub`
  and the focused date/history/dashboard/ledger/supplier suite (35 tests) passed.
- The selected date/range stepper now leads the shared Admin filter row before
  the preset chips. Its label padding is slightly tighter while preserving
  the two period arrows and 44px control height. The light/dark widget test
  checks leading order; `flutter analyze --no-pub` and the focused date,
  history, and future-date suite (19 tests) passed.
- Admin Dashboard Action needed tiles now use a shared 218×108 size, centered
  content, and bounded text so short and long alerts align in both themes.
  The Sales & orders chart draws a per-series vertical color gradient down to
  the zero baseline (with lighter Orders shading) and uses a 550ms cubic
  left-to-right reveal on first display and changed data. Identical refreshed
  data does not restart the animation; reduced-motion mode shows it immediately.
- The shared Admin date filter presets now use content-based widths with a
  uniform 44px height and matching padding, so selected checkmarks cannot
  truncate `This month` or `Custom range`. The picker is always labeled
  `Choose date`, including custom and year periods. Single-day labels show one
  date, while ranges show both endpoints; the existing callbacks still drive
  filtering. Light/dark tablet tests cover selected labels at 1.3x text scale.
- Suppliers now places the shared date bar directly below the page header,
  outside the supplier detail panel; changing it still reloads the selected
  supplier's purchase and return history. The Choose date action uses the same
  44px ChoiceChip styling and content-based width as the presets. Order History
  uses exclusive All orders, Paid, and Unpaid status chips. Paid-only history
  skips the unpaid-bill query, while Unpaid keeps the all-dates summary flow.
  Focused widget tests cover supplier placement/reload, chip sizing in both
  themes, and status transitions. No SQL changes.
