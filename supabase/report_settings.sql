-- Central presentation settings for every admin report preview and PDF export.
begin;
alter table public.admin_profile
  add column if not exists report_charts_enabled boolean not null default true,
  add column if not exists report_chart_placement text not null default 'inline'
    check (report_chart_placement in ('inline','separate')),
  add column if not exists report_show_logo boolean not null default true,
  add column if not exists report_header_title text not null default '',
  add column if not exists report_header_subtitle text not null default '',
  add column if not exists report_footer_note text not null default '';
notify pgrst, 'reload schema';
commit;
