import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/app_theme.dart';
import 'report_widgets.dart';

class ReportSettingsPanel extends StatefulWidget {
  const ReportSettingsPanel({super.key});
  @override
  State<ReportSettingsPanel> createState() => _ReportSettingsPanelState();
}

class _ReportSettingsPanelState extends State<ReportSettingsPanel> {
  bool _loading = true, _saving = false, _savingToggle = false;
  bool _charts = true, _logo = true;
  String _placement = 'inline';
  ReportPresentationSettings _savedSettings =
      const ReportPresentationSettings();
  final _title = TextEditingController();
  final _subtitle = TextEditingController();
  final _footer = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _subtitle.dispose();
    _footer.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final settings = await ReportPresentationSettings.load(
        forceRefresh: true,
      );
      if (mounted) {
        setState(() {
          _savedSettings = settings;
          _charts = settings.chartsEnabled;
          _logo = settings.showLogo;
          _placement = settings.chartPlacement;
          _title.text = settings.headerTitle;
          _subtitle.text = settings.headerSubtitle;
          _footer.text = settings.footerNote;
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load report settings: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final title = _title.text.trim();
      final subtitle = _subtitle.text.trim();
      final footer = _footer.text.trim();
      await _persist({
        'report_header_title': title,
        'report_header_subtitle': subtitle,
        'report_footer_note': footer,
      });
      final latest = _savedSettings;
      _savedSettings = ReportPresentationSettings(
        chartsEnabled: latest.chartsEnabled,
        chartPlacement: latest.chartPlacement,
        showLogo: latest.showLogo,
        headerTitle: title,
        headerSubtitle: subtitle,
        footerNote: footer,
      );
      ReportPresentationSettings.publish(_savedSettings);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Report settings saved. New previews and PDFs will use them.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save report settings: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _persist(Map<String, dynamic> changes) async {
    await Supabase.instance.client.rpc(
      'save_report_presentation_safe',
      params: {'p_settings': changes},
    );
  }

  Future<void> _saveImmediateSetting({
    bool? charts,
    bool? logo,
    String? placement,
  }) async {
    if (_savingToggle) return;
    final previous = _savedSettings;
    final next = ReportPresentationSettings(
      chartsEnabled: charts ?? previous.chartsEnabled,
      chartPlacement: placement ?? previous.chartPlacement,
      showLogo: logo ?? previous.showLogo,
      headerTitle: previous.headerTitle,
      headerSubtitle: previous.headerSubtitle,
      footerNote: previous.footerNote,
    );
    setState(() {
      _savingToggle = true;
      _charts = next.chartsEnabled;
      _logo = next.showLogo;
      _placement = next.chartPlacement;
    });
    // Publish optimistically so visible charts respond as soon as the switch
    // moves. Text fields are taken from the last saved snapshot, never drafts.
    ReportPresentationSettings.publish(next);
    try {
      await _persist({
        'report_charts_enabled': ?charts,
        'report_show_logo': ?logo,
        'report_chart_placement': ?placement,
      });
      final latest = _savedSettings;
      _savedSettings = ReportPresentationSettings(
        chartsEnabled: charts ?? latest.chartsEnabled,
        chartPlacement: placement ?? latest.chartPlacement,
        showLogo: logo ?? latest.showLogo,
        headerTitle: latest.headerTitle,
        headerSubtitle: latest.headerSubtitle,
        footerNote: latest.footerNote,
      );
      ReportPresentationSettings.publish(_savedSettings);
    } catch (error) {
      final latest = _savedSettings;
      final rollback = ReportPresentationSettings(
        chartsEnabled: previous.chartsEnabled,
        chartPlacement: previous.chartPlacement,
        showLogo: previous.showLogo,
        headerTitle: latest.headerTitle,
        headerSubtitle: latest.headerSubtitle,
        footerNote: latest.footerNote,
      );
      _savedSettings = rollback;
      ReportPresentationSettings.publish(rollback);
      if (mounted) {
        setState(() {
          _charts = previous.chartsEnabled;
          _logo = previous.showLogo;
          _placement = previous.chartPlacement;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update report setting: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingToggle = false);
    }
  }

  @override
  Widget build(BuildContext context) => _loading
      ? const Center(child: CircularProgressIndicator())
      : Builder(
          builder: (context) {
            final palette = PosPalette.of(context);
            Widget section({
              required String title,
              required List<Widget> children,
            }) => Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: palette.field,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: palette.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...children,
                ],
              ),
            );

            final content = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Report settings',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                const Text(
                  'These settings apply to every report preview and PDF export.',
                  style: TextStyle(color: Color(0xFF99A69B)),
                ),
                const SizedBox(height: 20),
                Container(
                  decoration: BoxDecoration(
                    color: PosPalette.of(context).panel,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: PosPalette.of(context).border),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        section(
                          title: 'Chart & Logo Display',
                          children: [
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Show charts in reports'),
                              subtitle: const Text(
                                'Include charts in report views and exported PDFs.',
                              ),
                              value: _charts,
                              activeThumbColor: AppTheme.posGreen,
                              onChanged: _savingToggle
                                  ? null
                                  : (v) => _saveImmediateSetting(charts: v),
                            ),
                            Padding(
                              padding: const EdgeInsets.only(
                                left: 12,
                                top: 4,
                                bottom: 8,
                              ),
                              child: Opacity(
                                opacity: _charts ? 1 : .5,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: SegmentedButton<String>(
                                    segments: const [
                                      ButtonSegment(
                                        value: 'inline',
                                        icon: Icon(Icons.view_stream_outlined),
                                        label: Text('Before table'),
                                      ),
                                      ButtonSegment(
                                        value: 'separate',
                                        icon: Icon(
                                          Icons.insert_drive_file_outlined,
                                        ),
                                        label: Text('After table'),
                                      ),
                                    ],
                                    selected: {_placement},
                                    onSelectionChanged:
                                        !_charts || _savingToggle
                                        ? null
                                        : (selection) => _saveImmediateSetting(
                                            placement: selection.first,
                                          ),
                                  ),
                                ),
                              ),
                            ),
                            const Divider(height: 18),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Show restaurant logo'),
                              value: _logo,
                              activeThumbColor: AppTheme.posGreen,
                              onChanged: _savingToggle
                                  ? null
                                  : (v) => _saveImmediateSetting(logo: v),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        section(
                          title: 'Header & Footer Text',
                          children: [
                            TextField(
                              controller: _title,
                              maxLength: 120,
                              decoration: const InputDecoration(
                                labelText: 'Custom report header title',
                                hintText: 'Leave empty to use restaurant name',
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              controller: _subtitle,
                              maxLength: 240,
                              decoration: const InputDecoration(
                                labelText: 'Header subtitle (optional)',
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              controller: _footer,
                              maxLength: 500,
                              maxLines: 2,
                              decoration: const InputDecoration(
                                labelText: 'Report footer note (optional)',
                                alignLabelWithHint: true,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Align(
                              alignment: Alignment.centerRight,
                              child: FilledButton.icon(
                                onPressed: _saving ? null : _save,
                                icon: const Icon(Icons.save_outlined),
                                label: Text(
                                  _saving ? 'Saving...' : 'Save text settings',
                                ),
                                style: const ButtonStyle(
                                  minimumSize: WidgetStatePropertyAll(
                                    Size(0, 44),
                                  ),
                                  padding: WidgetStatePropertyAll(
                                    EdgeInsets.symmetric(horizontal: 16),
                                  ),
                                  shape: WidgetStatePropertyAll(
                                    RoundedRectangleBorder(
                                      borderRadius: BorderRadius.all(
                                        Radius.circular(10),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
            return content;
          },
        );
}
