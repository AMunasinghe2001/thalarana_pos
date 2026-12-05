-- Apply after admin_profile_and_email.sql and report_settings.sql.
-- Normalize the legacy brand spelling in saved profile and report labels.
begin;

alter table public.admin_profile
  alter column restaurant_name set default 'Thal Arana Restaurant';

update public.admin_profile
set restaurant_name = case
      when lower(btrim(restaurant_name)) = 'thalarana rice & koththu'
        then 'Thal Arana Restaurant'
      else regexp_replace(restaurant_name, 'Thalarana', 'Thal Arana', 'gi')
    end,
    report_header_title = regexp_replace(coalesce(report_header_title, ''), 'Thalarana', 'Thal Arana', 'gi'),
    report_header_subtitle = regexp_replace(coalesce(report_header_subtitle, ''), 'Thalarana', 'Thal Arana', 'gi'),
    report_footer_note = regexp_replace(coalesce(report_footer_note, ''), 'Thalarana', 'Thal Arana', 'gi')
where restaurant_name ~* 'Thalarana'
   or report_header_title ~* 'Thalarana'
   or report_header_subtitle ~* 'Thalarana'
   or report_footer_note ~* 'Thalarana';

commit;
