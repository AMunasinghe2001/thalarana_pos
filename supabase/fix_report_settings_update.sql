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
  if exists (select 1 from private.admin_pin_secrets where singleton)
     and not private.is_admin_session() then
    raise exception 'Verified Admin session required';
  end if;
  if jsonb_typeof(p_settings) <> 'object'
     or length(coalesce(p_settings->>'report_header_title','')) > 120
     or length(coalesce(p_settings->>'report_header_subtitle','')) > 240
     or length(coalesce(p_settings->>'report_footer_note','')) > 500
     or coalesce(p_settings->>'report_chart_placement','inline') not in ('inline','separate') then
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
    report_charts_enabled = coalesce((p_settings->>'report_charts_enabled')::boolean, true),
    report_chart_placement = coalesce(p_settings->>'report_chart_placement','inline'),
    report_show_logo = coalesce((p_settings->>'report_show_logo')::boolean, true),
    report_header_title = coalesce(p_settings->>'report_header_title',''),
    report_header_subtitle = coalesce(p_settings->>'report_header_subtitle',''),
    report_footer_note = coalesce(p_settings->>'report_footer_note',''),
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
