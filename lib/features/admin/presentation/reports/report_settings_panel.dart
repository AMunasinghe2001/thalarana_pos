import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/admin_passcode_dialog.dart';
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
      final settings = ReportPresentationSettings(
        chartsEnabled: _charts,
        chartPlacement: _placement,
        showLogo: _logo,
        headerTitle: _title.text,
        headerSubtitle: _subtitle.text,
        footerNote: _footer.text,
      );
      await _persist(settings);
      _savedSettings = settings;
      ReportPresentationSettings.publish(settings);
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

  Future<void> _persist(ReportPresentationSettings settings) async {
    final client = Supabase.instance.client;
    try {
      await client.rpc(
        'save_report_presentation_safe',
        params: {'p_settings': settings.toJson()},
      );
    } on PostgrestException catch (error) {
      if (!error.message.toLowerCase().contains(
        'verified admin session required',
      )) {
        rethrow;
      }
      if (!mounted) throw StateError('Admin verification is required.');
      final verified = await showAdminPasscodeDialog(context);
      if (!mounted || !verified) {
        throw StateError('Admin verification was cancelled.');
      }
      await client.rpc(
        'save_report_presentation_safe',
        params: {'p_settings': settings.toJson()},
      );
    }
  }

  Future<void> _saveImmediateSetting({
    bool? charts,
    bool? logo,
    String? placement,
  }) async {
    if (_saving || _savingToggle) return;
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
      await _persist(next);
      _savedSettings = next;
    } catch (error) {
      ReportPresentationSettings.publish(previous);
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
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Show charts in reports'),
                          subtitle: const Text(
                            'Include charts in report views and exported PDFs.',
                          ),
                          value: _charts,
                          activeThumbColor: AppTheme.posGreen,
                          onChanged: _saving || _savingToggle
                              ? null
                              : (v) => _saveImmediateSetting(charts: v),
                        ),
                        if (_charts)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 12),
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
                                onSelectionChanged: _saving || _savingToggle
                                    ? null
                                    : (selection) => _saveImmediateSetting(
                                        placement: selection.first,
                                      ),
                              ),
                            ),
                          ),
                        const Divider(),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Show restaurant logo'),
                          value: _logo,
                          activeThumbColor: AppTheme.posGreen,
                          onChanged: _saving || _savingToggle
                              ? null
                              : (v) => _saveImmediateSetting(logo: v),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _title,
                          decoration: const InputDecoration(
                            labelText: 'Custom report header title',
                            hintText: 'Leave empty to use restaurant name',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _subtitle,
                          decoration: const InputDecoration(
                            labelText: 'Header subtitle (optional)',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _footer,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Report footer note (optional)',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: _saving || _savingToggle ? null : _save,
                    icon: const Icon(Icons.save_outlined),
                    label: Text(_saving ? 'Saving...' : 'Save text settings'),
                  ),
                ),
              ],
            );
            return content;
          },
        );
}
