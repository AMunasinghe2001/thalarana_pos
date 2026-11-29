-- OPTIONAL SUPABASE-NATIVE SCHEDULER.
-- External schedulers (for example Google Cloud Scheduler) do not need this
-- file. Run it only if Supabase Cron should invoke the Edge Function instead.
-- Run after deploying daily-business-report with --no-verify-jwt.
-- Replace both CHANGE_ME values before running this script.
-- 18:29 UTC is 23:59 in Asia/Colombo (Sri Lanka has no DST).

create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net with schema extensions;

-- Create the Vault values on the first run and update the same named values on
-- later runs. This makes the setup safe to rerun without secrets_name_idx
-- duplicate-key errors.
do $vault_setup$
declare
  v_project_url constant text := 'https://CHANGE_ME_PROJECT_REF.supabase.co';
  v_cron_secret constant text := 'CHANGE_ME_SAME_VALUE_AS_REPORT_CRON_SECRET';
  v_secret_id uuid;
begin
  if v_project_url like '%CHANGE_ME%'
    or v_cron_secret like '%CHANGE_ME%' then
    raise exception 'Replace both CHANGE_ME values before running this script';
  end if;

  select id into v_secret_id
  from vault.secrets
  where name = 'daily_report_project_url';

  if v_secret_id is null then
    perform vault.create_secret(
      v_project_url,
      'daily_report_project_url',
      'Supabase project URL used by the daily report cron'
    );
  else
    perform vault.update_secret(
      v_secret_id,
      v_project_url,
      'daily_report_project_url',
      'Supabase project URL used by the daily report cron'
    );
  end if;

  v_secret_id := null;
  select id into v_secret_id
  from vault.secrets
  where name = 'daily_report_cron_secret';

  if v_secret_id is null then
    perform vault.create_secret(
      v_cron_secret,
      'daily_report_cron_secret',
      'Authentication secret used only by the daily report cron'
    );
  else
    perform vault.update_secret(
      v_secret_id,
      v_cron_secret,
      'daily_report_cron_secret',
      'Authentication secret used only by the daily report cron'
    );
  end if;
end;
$vault_setup$;

select cron.unschedule(jobid)
from cron.job
where jobname = 'daily-business-report-2359-colombo';

select cron.schedule(
  'daily-business-report-2359-colombo',
  '29 18 * * *',
  $cron$
    select net.http_post(
      url := (
        select decrypted_secret
        from vault.decrypted_secrets
        where name = 'daily_report_project_url'
      ) || '/functions/v1/daily-business-report',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-cron-secret', (
          select decrypted_secret
          from vault.decrypted_secrets
          where name = 'daily_report_cron_secret'
        )
      ),
      body := '{}'::jsonb
    ) as request_id;
  $cron$
);

-- Verification queries:
select jobid, jobname, schedule, active from cron.job
where jobname = 'daily-business-report-2359-colombo';
