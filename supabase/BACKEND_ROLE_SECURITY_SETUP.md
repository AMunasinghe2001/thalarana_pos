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

For installations that already applied `backend_role_security.sql`, also apply
`admin_pin_missing_status.sql`. It lets the PIN dialog distinguish an
uninitialized PIN from an incorrect PIN while keeping verification restricted
to Admin sessions. Once applied, an Admin account can create the first PIN in
the Admin access dialog by entering and confirming a 4-digit PIN. The
`set_admin_pin` RPC rejects this setup path once a PIN has already been set.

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

3. Initialize a new four-digit Admin PIN hash in the SQL editor. The old
   readable PIN is removed by the migration and cannot be recovered from the
   app. There is no default PIN such as `1234`; choose and securely share the
   PIN with staff who need protected access:

   ```sql
   insert into private.admin_pin_secrets(singleton, pin_hash)
   values (true, crypt('<NEW_FOUR_DIGIT_PIN>', gen_salt('bf', 12)))
   on conflict (singleton) do update
     set pin_hash = excluded.pin_hash, updated_at = now();
   ```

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
row in `private.staff_roles`; the Admin PIN is then verified through the
database and its short-lived verification is bound to that Auth session.
