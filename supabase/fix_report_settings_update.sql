-- Fix report settings saving on projects that already applied backend_role_security.sql.
-- Run this once in the Supabase SQL Editor after backend_role_security.sql.
begin;

create or replace function public.save_report_presentation_safe(p_settings jsonb)
returns void language plpgsql security definer
set search_path = public, private, auth, pg_temp as $$
declare
  v_profile_id uuid;
begin
  if not private.is_admin() then
    raise exception 'Admin account required';
  end if;
  if jsonb_typeof(p_settings) <> 'object'
     or not (p_settings ?| array[
       'report_charts_enabled', 'report_chart_placement', 'report_show_logo',
       'report_header_title', 'report_header_subtitle', 'report_footer_note'
     ])
     or (p_settings ? 'report_charts_enabled' and jsonb_typeof(p_settings->'report_charts_enabled') <> 'boolean')
     or (p_settings ? 'report_show_logo' and jsonb_typeof(p_settings->'report_show_logo') <> 'boolean')
     or (p_settings ? 'report_chart_placement' and (jsonb_typeof(p_settings->'report_chart_placement') <> 'string' or p_settings->>'report_chart_placement' not in ('inline','separate')))
     or (p_settings ? 'report_header_title' and (jsonb_typeof(p_settings->'report_header_title') <> 'string' or length(p_settings->>'report_header_title') > 120))
     or (p_settings ? 'report_header_subtitle' and (jsonb_typeof(p_settings->'report_header_subtitle') <> 'string' or length(p_settings->>'report_header_subtitle') > 240))
     or (p_settings ? 'report_footer_note' and (jsonb_typeof(p_settings->'report_footer_note') <> 'string' or length(p_settings->>'report_footer_note') > 500)) then
    raise exception 'Invalid report presentation settings';
  end if;

  select id into v_profile_id
  from public.admin_profile
  order by updated_at desc, id
  limit 1;
  if v_profile_id is null then
    raise exception 'Admin profile is not initialized';
  end if;

  update public.admin_profile set
    report_charts_enabled = case when p_settings ? 'report_charts_enabled' then (p_settings->>'report_charts_enabled')::boolean else report_charts_enabled end,
    report_chart_placement = case when p_settings ? 'report_chart_placement' then p_settings->>'report_chart_placement' else report_chart_placement end,
    report_show_logo = case when p_settings ? 'report_show_logo' then (p_settings->>'report_show_logo')::boolean else report_show_logo end,
    report_header_title = case when p_settings ? 'report_header_title' then p_settings->>'report_header_title' else report_header_title end,
    report_header_subtitle = case when p_settings ? 'report_header_subtitle' then p_settings->>'report_header_subtitle' else report_header_subtitle end,
    report_footer_note = case when p_settings ? 'report_footer_note' then p_settings->>'report_footer_note' else report_footer_note end,
    updated_at = now()
  where id = v_profile_id;

  if not found then
    raise exception 'Admin profile is not initialized';
  end if;
end;
$$;

revoke all on function public.save_report_presentation_safe(jsonb) from public, anon;
grant execute on function public.save_report_presentation_safe(jsonb) to authenticated;
notify pgrst, 'reload schema';
commit;
