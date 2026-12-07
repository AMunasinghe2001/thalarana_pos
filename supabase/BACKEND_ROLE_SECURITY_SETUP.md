# Backend role and secrets hardening

## Migration order

This repository keeps SQL upgrades as manually applied scripts rather than an
ordered `supabase/migrations` directory. Apply the existing schema and feature
scripts in their documented dependency order first. Apply
`backend_role_security.sql` last, after all development access scripts and
after at least:

- `admin_profile_and_email.sql`, `admin_settings_extended.sql`,
  `customer_history.sql`, and `report_settings.sql`
- the checkout, stock, order history, void/correction, cash tender, and supplier
  scripts used by this installation
- `daily_report_email_automation.sql` and `discount_audit.sql`

The hardening script removes `anon` table/sequence/function access, strips the
legacy plaintext PIN and Resend key columns, and revokes the old profile and
discount RPCs. Do not re-run a development access script after it; those
scripts restore anonymous grants. `discount_audit.sql` must be applied before
the hardening script so its audit table and base function exist for the safe
replacement.

For installations that already applied `backend_role_security.sql`, apply
`admin_pin_policy.sql` after it. This replaces the earlier
`admin_pin_missing_status.sql` setup and provides the six-digit PIN policy,
Admin-only status lookup, and enable/disable RPCs. Do not use the legacy
`admin_pin_missing_status.sql` as the final PIN migration. With no PIN saved,
the Admin button opens Admin directly. An administrator can then enable PIN
protection and set/confirm a six-digit PIN in Admin Settings. After that,
Admin entry requires the PIN; entering all six digits verifies and opens
Admin automatically.

Apply `admin_pin_activity_refresh.sql` after `admin_pin_policy.sql` to enable
the Admin workspace's five-minute inactivity lock and active-session renewal.
PIN-protected Admin sessions renew while the user is active and lock for PIN
re-entry after five minutes without input. PIN-disabled installations remain
unlocked and do not need this RPC for normal use.

Apply `assets.sql` after `backend_role_security.sql` and the applicable Admin
PIN policy (`admin_pin_policy.sql`, or `fix_admin_writes_when_pin_disabled.sql`
for installations that already use backend hardening). This creates the
managed `asset_categories` list and `assets` records. Both tables have their
own restrictive Admin-session policies, so Cashier accounts cannot read or
change fixed-asset data, while Admin access continues to work before a PIN is
configured and requires a verified PIN session after one is configured.

Apply `asset_category_icons.sql` after `assets.sql` to save the icon choice
for each category. Existing built-in categories receive their current matching
icons; new categories can choose an icon in the category form, and existing
ones can change it from Manage asset categories.

Apply `finance_category_rename.sql` after `finance_categories.sql` and
`backend_role_security.sql` to enable Admin-PIN-protected category renaming in
Income & Expenses > Manage categories. Renaming affects new entries; historical
ledger entries retain the category name saved when they were recorded. The
system `Asset purchase` and `Supplier payment` categories are locked because
automatic asset and supplier payments depend on them. Apply
`supplier_payment_expense_category.sql` to existing databases after the finance
category, category rename, and supplier payment SQL setup scripts; it adds or
reactivates the supplier payment category and protects it from manual edits.

To link fixed-asset purchases to Income & Expenses, apply
`asset_purchase_expenses.sql` after `assets.sql`, `finance_categories.sql`,
`cash_drawer_payment_method.sql`, and the backend Admin/PIN policies. It adds
the optional paid amount and payment history, and records each actual payment
once under the `Asset purchase` expense category. Only the paid amount is
included in expenses; any outstanding balance is recorded when a later payment
is made from the Assets page. Since this uses `finance_entries`, existing
Income & Expenses and business reports include the payment automatically.
Asset purchase expense records remain linked to their asset payments and are
corrected through the Assets workflow.

Optional starter/demo equipment rows can be inserted after that migration by
running `sample_assets.sql` in the Supabase SQL Editor. They are clearly tagged
as demo records and start with no payments, so they do not add made-up expenses
to the financial reports. Replace or remove them with the restaurant's actual
asset and payment information.

Apply `first_admin_bootstrap.sql` after `backend_role_security.sql`. In a clean
handoff database, the only verified Auth account can receive the `admin` app
role automatically during signup or its first sign-in. The same email and
password then work for POS; opening Admin uses the separate Admin PIN. Later
accounts are not assigned a role automatically.

If `backend_role_security.sql` is already installed, also apply
`fix_admin_writes_when_pin_disabled.sql`. This lets the first Admin manage the
menu before an Admin PIN has been configured. Once a PIN is configured, Admin
writes require a valid PIN verification for the current Auth session.

Before handoff, enable email sign-ups in the Supabase Auth settings. The app's
first-account registration sends an email OTP. OTP login does not create users;
if the email has no account, Supabase returns `Signups not allowed for otp`,
which the app presents as â€œNo account was found; create an account first.â€ If
new-user sign-ups are disabled in Supabase Auth, registration itself will be
rejected and the app will explain that sign-ups must be enabled.

## Assign staff and initialize the Admin PIN

1. For a clean client handoff, run `reset_for_new_restaurant_handoff.sql` in
   the Supabase SQL Editor. It clears `auth.users` and all `public`/`private`
   app records while keeping database objects and the bootstrap function.
2. The owner creates an account in the app and verifies the email. As the only
   verified account in the empty database, that account becomes Admin and can
   also use POS with the same login. Configure the separate Admin PIN in Admin
   Settings; before the first PIN is configured, Admin opens directly so the
   owner can set it.
3. If additional staff accounts are needed, create/confirm them in Supabase
   Auth, then assign each UUID in SQL. Only `admin` and `cashier` are accepted:

   ```sql
   insert into private.staff_roles(user_id, role)
   values ('<AUTH_USER_UUID>', 'admin')
   on conflict (user_id) do update set role = excluded.role;
   ```

4. Do not insert a default PIN. The database stores only a hash; setting a PIN
   verifies it immediately for the current Auth session. Unassigned accounts
   remain denied access.

## Configure and deploy report email

Rotate any Resend key previously saved in `admin_profile` or entered in the
old client UI. Configure the replacement as Supabase Edge Function secrets,
along with the verified sender:

```text
RESEND_API_KEY=<new Resend API key>
REPORT_FROM_EMAIL=<verified sender name and address>
```

Deploy `send-test-report` with normal JWT verification enabled. It validates
the bearer session and requires the database role `admin` before sending.
From the repository root, deploy it with:

```powershell
supabase functions deploy send-test-report
```

Keep the existing scheduled `daily-business-report` deployment and its
`REPORT_CRON_SECRET`; that function continues to use the same server-side
`RESEND_API_KEY` and `REPORT_FROM_EMAIL` secrets. Never put either Resend or
Supabase service-role secrets in Flutter `.env` values or source control.

The Flutter app now starts at sign-in. A valid Auth session must also have a
row in `private.staff_roles`. When Admin PIN protection is enabled, the PIN is
verified through the database and its short-lived verification is bound to
that Auth session.





## Wallet approvals

Apply `wallet_approvals.sql` after `backend_role_security.sql`,
`business_accounts.sql`, `cashier_shifts.sql`, `split_payments.sql`,
`finance_categories.sql`, and the supplier/asset finance-link scripts. It adds an
Admin Wallet page and a separate approval ledger. Admin writes pass through
`private.is_admin_session()`, so an Admin can use it directly when the PIN is
disabled and must have a verified PIN session when PIN protection is enabled.
Cashiers and anonymous clients cannot read or write wallet entries.

Card and bank-transfer orders (including split-payment lines) create pending
inflows with source keys to prevent duplicate queue entries. Installing the
migration also queues existing completed card/transfer orders and existing
cash receipts as one pending summary per business date. For the requested
manual deposits in this restaurant, run
`wallet_initial_owner_topups.sql` after the wallet migration; it records two
pending Rs. 50,000 owner-capital entries (Rs. 100,000 total). Cash is aggregated
from cash orders and cash split lines only when an Admin prepares a dated daily
summary; card/transfer payments are excluded. Every new finance expense creates
a pending wallet deduction. Accepting an expense checks that the accepted wallet
balance covers it. Owner top-ups also enter the approval queue. Rejected or
pending rows do not change the wallet balance; accepted rows form the balance
ledger. The migration does not rewrite checkout, finance, supplier, asset, or
daily-email workflows.
