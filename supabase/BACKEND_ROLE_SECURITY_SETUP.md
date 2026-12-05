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

## Assign staff and initialize the Admin PIN

1. Create/confirm staff users in Supabase Auth. Sign-up does not grant an app
   role by itself.
2. In the SQL editor, assign each Auth user UUID. Only `admin` and `cashier`
   are accepted:

   ```sql
   insert into private.staff_roles(user_id, role)
   values ('<AUTH_USER_UUID>', 'admin')
   on conflict (user_id) do update set role = excluded.role;
   ```

3. Do not insert a default PIN. Configure the first six-digit PIN from Admin
   Settings after signing in with an account assigned the `admin` role. The
   database stores only a hash; setting a PIN verifies it immediately for the
   current Auth session.

4. Confirm every cashier has a `cashier` row and every administrator has an
   `admin` row before they sign in. Unassigned Auth accounts are denied access.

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
