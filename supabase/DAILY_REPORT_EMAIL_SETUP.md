# Automated daily email report

The `daily-business-report` Edge Function sends one report for the Sri Lanka
business date at **23:59 Asia/Colombo**, even when the POS application is closed.
An external HTTP scheduler is the primary setup below. The Supabase-native cron
script remains available as an optional alternative.

## 1. Apply the database migration

Run `daily_report_email_automation.sql` in the Supabase SQL Editor. This creates
the private delivery log and the atomic claim/finish functions that prevent the
same daily report from being sent twice.

The reporting RPC migrations must also be installed:

- `business_report_hourly_trend.sql`
- `top_selling_products.sql`

## 2. Configure production secrets

In **Supabase Dashboard > Edge Functions > Secrets**, add:

- `RESEND_API_KEY`: the Resend API key.
- `REPORT_CRON_SECRET`: a long random value shared only with the scheduler.
- `REPORT_FROM_EMAIL`: for example `Thal Arana POS <reports@example.com>`.

The domain in `REPORT_FROM_EMAIL` must be verified in Resend. The function uses
Supabase's server-side secret key automatically and never exposes it to Flutter.

## 3. Deploy

From the project root:

```powershell
supabase functions deploy daily-business-report --no-verify-jwt
```

JWT verification is disabled because this is a server-to-server HTTP endpoint.
The function itself requires either of these values to match
`REPORT_CRON_SECRET` exactly:

- `x-cron-secret: <secret>`
- `Authorization: Bearer <secret>`

A missing or incorrect secret receives HTTP `401` before any report data is
loaded. `RESEND_API_KEY`, `REPORT_FROM_EMAIL`, and `REPORT_CRON_SECRET` are all
required Edge Function environment variables; none is read from the request or
from the `admin_profile.resend_api_key` column.

## 4. Configure an external HTTP scheduler

Configure a daily `POST` request with:

- URL: `https://<project-ref>.supabase.co/functions/v1/daily-business-report`
- Schedule: `59 23 * * *`
- Time zone: `Asia/Colombo`
- Header: `Content-Type: application/json`
- Header: `x-cron-secret: <the REPORT_CRON_SECRET value>`
- Body: `{}`

For Google Cloud Scheduler, the equivalent command is:

```bash
gcloud scheduler jobs create http thalarana-daily-business-report \
  --location=asia-south1 \
  --schedule="59 23 * * *" \
  --time-zone="Asia/Colombo" \
  --uri="https://<project-ref>.supabase.co/functions/v1/daily-business-report" \
  --http-method=POST \
  --headers="Content-Type=application/json,x-cron-secret=<REPORT_CRON_SECRET>" \
  --message-body="{}"
```

Do not add the shared secret to source control or scheduler logs.

To test the deployed endpoint manually:

```bash
curl -i -X POST \
  "https://<project-ref>.supabase.co/functions/v1/daily-business-report" \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer <REPORT_CRON_SECRET>" \
  -d '{}'
```

The default report date is calculated inside the function in
`Asia/Colombo`. An authenticated manual backfill may pass
`{"business_date":"YYYY-MM-DD"}`.

## 5. Optional: use Supabase Cron instead

Open `daily_report_email_cron.sql`, replace its two `CHANGE_ME` values, and run
it once in the SQL Editor. Its UTC cron expression is `29 18 * * *`, equivalent
to 23:59 in Asia/Colombo.

The script is rerunnable: named Vault secrets are created on the first run and
updated on later runs. It does not delete existing secrets. Leaving either
`CHANGE_ME` placeholder unchanged stops with a clear error before changing
Vault or cron configuration.

The value stored as `daily_report_cron_secret` in Vault must exactly match the
Edge Function secret named `REPORT_CRON_SECRET`.

Do not enable both external scheduling and Supabase Cron unless intentional.
Database and Resend idempotency still prevent duplicate delivery for the same
business date, but running only one scheduler keeps operations clearer.

## 6. Configure the recipient

In the POS, open **Admin > Business Profile & Reports**, enter the report email,
enable the daily report, and save. The recipient email is stored in
`admin_profile`; the Resend key stays in Edge Function Secrets.

## Verification

After the first run, inspect:

```sql
select * from public.daily_report_deliveries order by business_date desc;
select * from cron.job_run_details order by start_time desc limit 10;
```

A successful row has `status = 'sent'` and a Resend `provider_message_id`.
Failed attempts retain a short error message and are retryable. A successful
business date is never claimed again. The Resend request also uses the stable
idempotency key `daily-business-report/<business-date>` so scheduler retries do
not create a second email.
