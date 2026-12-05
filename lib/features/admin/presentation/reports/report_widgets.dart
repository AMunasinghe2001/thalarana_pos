import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/restaurant_logo.dart';
import '../../../../core/utils/business_name.dart';

/// The same quiet zebra stripe on report previews and exported PDFs.
const reportAlternateRowColor = Color(0xFFF3F7F4);

Color reportPreviewRowColor(int dataRowIndex) =>
    dataRowIndex.isOdd ? reportAlternateRowColor : Colors.white;

PdfColor reportPdfRowColor(int dataRowIndex) =>
    dataRowIndex.isOdd ? PdfColor.fromHex('#F3F7F4') : PdfColors.white;

/// The bundled portrait contains circular artwork within a large outer margin.
/// Both renderers use the same square crop before fitting it into a badge.
Future<Uint8List> _loadReportLogoArtwork() async {
  final asset = await rootBundle.load(RestaurantLogo.assetPath);
  final source = img.decodeImage(asset.buffer.asUint8List());
  if (source == null) throw StateError('Could not decode restaurant logo');
  final side = (source.width * 870 / 896).round().clamp(
    1,
    source.width < source.height ? source.width : source.height,
  );
  final left = (source.width * 16 / 896).round().clamp(0, source.width - side);
  final top = (source.height * 105 / 1195).round().clamp(
    0,
    source.height - side,
  );
  return Uint8List.fromList(
    img.encodePng(img.copyCrop(source, left, top, side, side)),
  );
}

final Future<Uint8List> _reportLogoArtwork = _loadReportLogoArtwork();

class ReportHeaderLogo extends StatelessWidget {
  const ReportHeaderLogo({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 54,
    height: 54,
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: Colors.white,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.black26),
    ),
    child: ClipOval(
      child: FutureBuilder<Uint8List>(
        future: _reportLogoArtwork,
        builder: (context, snapshot) => snapshot.hasData
            ? Image.memory(
                snapshot.data!,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
                gaplessPlayback: true,
              )
            : const SizedBox.shrink(),
      ),
    ),
  );
}

pw.Widget reportPdfLogoBadge(pw.MemoryImage image) => pw.Container(
  width: 54,
  height: 54,
  padding: const pw.EdgeInsets.all(4),
  decoration: pw.BoxDecoration(
    color: PdfColors.white,
    shape: pw.BoxShape.circle,
    border: pw.Border.all(color: PdfColors.grey400),
  ),
  child: pw.ClipOval(child: pw.Image(image, fit: pw.BoxFit.contain)),
);

class ReportKpiCard extends StatelessWidget {
  const ReportKpiCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.color = AppTheme.posGreen,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 210,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: PosPalette.of(context).panel,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: PosPalette.of(context).border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(height: 10),
        Text(
          label,
          style: const TextStyle(color: Color(0xFF99A69B), fontSize: 12),
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ),
      ],
    ),
  );
}

class ReportBarItem {
  const ReportBarItem({
    required this.label,
    required this.valueLabel,
    required this.fraction,
    this.color = AppTheme.posGreen,
  });

  final String label;
  final String valueLabel;
  final double fraction;
  final Color color;
}

class ReportChartSection {
  const ReportChartSection({required this.title, required this.items});
  final String title;
  final List<ReportBarItem> items;
}

class ReportExtraTable {
  const ReportExtraTable({
    required this.title,
    required this.columns,
    required this.rows,
    this.note,
  });
  final String title;
  final List<String> columns;
  final List<List<String>> rows;
  final String? note;
}

class ReportBarChartCard extends StatelessWidget {
  const ReportBarChartCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.items,
    this.emptyText = 'No data available.',
  });

  final String title;
  final String subtitle;
  final List<ReportBarItem> items;
  final String emptyText;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: PosPalette.of(context).panel,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: PosPalette.of(context).border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: const TextStyle(color: Color(0xFF99A69B), fontSize: 12),
        ),
        const SizedBox(height: 16),
        if (items.isEmpty)
          Text(
            emptyText,
            style: const TextStyle(color: Color(0xFF99A69B), fontSize: 12),
          )
        else
          for (final item in items) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  item.valueLabel,
                  style: TextStyle(
                    color: item.color,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: item.fraction.clamp(0.0, 1.0),
              minHeight: 7,
              borderRadius: BorderRadius.circular(6),
              backgroundColor: PosPalette.of(context).border,
              valueColor: AlwaysStoppedAnimation<Color>(item.color),
            ),
            const SizedBox(height: 12),
          ],
      ],
    ),
  );
}

class ReportTableCard extends StatelessWidget {
  const ReportTableCard({
    super.key,
    required this.title,
    required this.columns,
    required this.rows,
    this.emptyText = 'No records found.',
  });

  final String title;
  final List<String> columns;
  final List<List<String>> rows;
  final String emptyText;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: PosPalette.of(context).panel,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: PosPalette.of(context).border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 14),
        if (rows.isEmpty)
          Text(
            emptyText,
            style: const TextStyle(color: Color(0xFF99A69B), fontSize: 12),
          )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowColor: WidgetStatePropertyAll(
                Colors.white.withValues(alpha: .04),
              ),
              columns: [
                for (final col in columns)
                  DataColumn(
                    label: Text(
                      col,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
              rows: [
                for (var rowIndex = 0; rowIndex < rows.length; rowIndex++)
                  DataRow(
                    color: WidgetStatePropertyAll(
                      rowIndex.isOdd
                          ? Colors.white.withValues(alpha: .05)
                          : Colors.transparent,
                    ),
                    cells: [
                      for (final cell in rows[rowIndex]) DataCell(Text(cell)),
                    ],
                  ),
              ],
            ),
          ),
      ],
    ),
  );
}

class ReportViewToggle extends StatelessWidget {
  const ReportViewToggle({
    super.key,
    required this.pdfPreview,
    required this.onChanged,
  });

  final bool pdfPreview;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class ReportPresentationSettings {
  const ReportPresentationSettings({
    this.chartsEnabled = true,
    this.chartPlacement = 'inline',
    this.showLogo = true,
    this.headerTitle = '',
    this.headerSubtitle = '',
    this.footerNote = '',
  });

  final bool chartsEnabled, showLogo;
  final String chartPlacement, headerTitle, headerSubtitle, footerNote;
  static final revision = ValueNotifier<int>(0);
  static ReportPresentationSettings? _cachedSettings;

  factory ReportPresentationSettings.fromJson(Map<String, dynamic> row) =>
      ReportPresentationSettings(
        chartsEnabled: row['report_charts_enabled'] != false,
        chartPlacement: row['report_chart_placement'] == 'separate'
            ? 'separate'
            : 'inline',
        showLogo: row['report_show_logo'] != false,
        headerTitle:
            (row['report_header_title'] as String? ?? '').trim().isEmpty
            ? ''
            : displayBusinessName(row['report_header_title'] as String?),
        headerSubtitle: row['report_header_subtitle'] as String? ?? '',
        footerNote: row['report_footer_note'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
    'report_charts_enabled': chartsEnabled,
    'report_chart_placement': chartPlacement,
    'report_show_logo': showLogo,
    'report_header_title': headerTitle.trim(),
    'report_header_subtitle': headerSubtitle.trim(),
    'report_footer_note': footerNote.trim(),
  };

  String get displayTitle =>
      headerTitle.trim().isEmpty ? 'THAL ARANA RESTAURANT' : headerTitle.trim();

  static void publish(ReportPresentationSettings settings) {
    _cachedSettings = settings;
    revision.value++;
  }

  static Future<ReportPresentationSettings> load({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _cachedSettings != null) return _cachedSettings!;
    try {
      final row = await Supabase.instance.client.rpc('get_admin_profile_safe');
      if (row is! Map<String, dynamic>) {
        return const ReportPresentationSettings();
      }
      final settings = ReportPresentationSettings.fromJson(row);
      _cachedSettings = settings;
      return settings;
    } catch (_) {
      // Existing installations without report_settings.sql retain defaults.
      return const ReportPresentationSettings();
    }
  }
}

/// Applies the shared chart preference to report charts rendered outside the
/// printable report preview (for example, interactive dashboard charts).
class ReportChartVisibility extends StatefulWidget {
  const ReportChartVisibility({super.key, required this.child});

  final Widget child;

  @override
  State<ReportChartVisibility> createState() => _ReportChartVisibilityState();
}

class _ReportChartVisibilityState extends State<ReportChartVisibility> {
  bool _enabled = false;

  @override
  void initState() {
    super.initState();
    ReportPresentationSettings.revision.addListener(_reload);
    _load();
  }

  Future<void> _load() async {
    final settings = await ReportPresentationSettings.load();
    if (mounted) setState(() => _enabled = settings.chartsEnabled);
  }

  void _reload() => _load();

  @override
  void dispose() {
    ReportPresentationSettings.revision.removeListener(_reload);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
    alignment: Alignment.topCenter,
    child: _enabled ? widget.child : const SizedBox.shrink(),
  );
}

class ReportPaperPreview extends StatefulWidget {
  const ReportPaperPreview({
    super.key,
    required this.reportTitle,
    required this.subtitle,
    required this.kpis,
    required this.columns,
    required this.rows,
    this.totalRow,
    this.balanceRow,
    this.balanceIsLoss = false,
    this.tableNote,
    this.extraTables = const [],
    this.chartTitle,
    this.chartItems = const [],
    this.chartSections = const [],
    this.emptyText = 'No records found for this period.',
  });

  final String reportTitle;
  final String subtitle;
  final List<(String, String)> kpis;
  final List<String> columns;
  final List<List<String>> rows;
  final List<String>? totalRow;
  final List<String>? balanceRow;
  final bool balanceIsLoss;
  final String? tableNote;
  final List<ReportExtraTable> extraTables;
  final String? chartTitle;
  final List<ReportBarItem> chartItems;
  final List<ReportChartSection> chartSections;
  final String emptyText;

  @override
  State<ReportPaperPreview> createState() => _ReportPaperPreviewState();
}

class _ReportPaperPreviewState extends State<ReportPaperPreview> {
  late Future<ReportPresentationSettings> _settings;

  @override
  void initState() {
    super.initState();
    _settings = ReportPresentationSettings.load();
    ReportPresentationSettings.revision.addListener(_reload);
  }

  void _reload() => setState(() {
    _settings = ReportPresentationSettings.load();
  });

  @override
  void dispose() {
    ReportPresentationSettings.revision.removeListener(_reload);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<ReportPresentationSettings>(
        future: _settings,
        builder: (context, snapshot) => _ReportPaperContent(
          reportTitle: widget.reportTitle,
          subtitle: widget.subtitle,
          kpis: widget.kpis,
          columns: widget.columns,
          rows: widget.rows,
          totalRow: widget.totalRow,
          balanceRow: widget.balanceRow,
          balanceIsLoss: widget.balanceIsLoss,
          tableNote: widget.tableNote,
          extraTables: widget.extraTables,
          chartTitle: widget.chartTitle,
          chartItems: widget.chartItems,
          chartSections: widget.chartSections,
          emptyText: widget.emptyText,
          settings: snapshot.data ?? const ReportPresentationSettings(),
        ),
      );
}

class _ReportPaperContent extends StatelessWidget {
  const _ReportPaperContent({
    required this.reportTitle,
    required this.subtitle,
    required this.kpis,
    required this.columns,
    required this.rows,
    this.totalRow,
    this.balanceRow,
    this.balanceIsLoss = false,
    this.tableNote,
    this.extraTables = const [],
    required this.settings,
    this.chartTitle,
    this.chartItems = const [],
    this.chartSections = const [],
    this.emptyText = 'No records found for this period.',
  });

  final String reportTitle;
  final String subtitle;
  final List<(String, String)> kpis;
  final List<String> columns;
  final List<List<String>> rows;
  final List<String>? totalRow;
  final List<String>? balanceRow;
  final bool balanceIsLoss;
  final String? tableNote;
  final List<ReportExtraTable> extraTables;
  final String? chartTitle;
  final List<ReportBarItem> chartItems;
  final List<ReportChartSection> chartSections;
  final String emptyText;
  final ReportPresentationSettings settings;

  List<ReportChartSection> get _charts => !settings.chartsEnabled
      ? const []
      : [
          if (chartItems.isNotEmpty)
            ReportChartSection(
              title: chartTitle ?? 'Chart summary',
              items: chartItems,
            ),
          ...chartSections,
        ];

  List<Widget> _chartWidgets() => [
    for (final section in _charts) ...[
      const SizedBox(height: 18),
      Text(
        section.title,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 10),
      for (final item in section.items) ...[
        Row(
          children: [
            Expanded(
              child: Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              item.valueLabel,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 4),
        LinearProgressIndicator(
          value: item.fraction.clamp(0.0, 1.0),
          minHeight: 6,
          color: Colors.black87,
          backgroundColor: Colors.black12,
        ),
        const SizedBox(height: 9),
      ],
    ],
  ];

  Widget _table() => rows.isEmpty && totalRow == null && balanceRow == null
      ? Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(emptyText, style: const TextStyle(color: Colors.black54)),
        )
      : Table(
          border: TableBorder.all(color: Colors.black26),
          children: [
            TableRow(
              decoration: const BoxDecoration(color: Color(0xFFEEEEEE)),
              children: [
                for (final col in columns)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      col,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 11,
                        color: Colors.black87,
                      ),
                    ),
                  ),
              ],
            ),
            for (var rowIndex = 0; rowIndex < rows.length; rowIndex++)
              TableRow(
                decoration: BoxDecoration(
                  color: reportPreviewRowColor(rowIndex),
                ),
                children: [
                  for (final cell in rows[rowIndex])
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        cell,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                ],
              ),
            if (totalRow != null)
              TableRow(
                decoration: const BoxDecoration(color: Color(0xFFE4EBE6)),
                children: [
                  for (final cell in totalRow!)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        cell,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black87,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                ],
              ),
            if (balanceRow != null)
              TableRow(
                decoration: BoxDecoration(
                  color: balanceIsLoss
                      ? const Color(0xFFFFE7E2)
                      : const Color(0xFFE0F3E8),
                ),
                children: [
                  for (final cell in balanceRow!)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        cell,
                        style: TextStyle(
                          fontSize: 11,
                          color: balanceIsLoss
                              ? const Color(0xFFAA382D)
                              : const Color(0xFF116B40),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        );

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
    ),
    child: DefaultTextStyle(
      style: const TextStyle(color: Colors.black87, fontSize: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (settings.showLogo) ...[
                const ReportHeaderLogo(),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      settings.displayTitle,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Colors.black87,
                      ),
                    ),
                    if (settings.headerSubtitle.trim().isNotEmpty)
                      Text(
                        settings.headerSubtitle,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black54,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            reportTitle.toUpperCase(),
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Colors.black54,
            ),
          ),
          const Divider(color: Colors.black54, thickness: 1, height: 22),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 11, color: Colors.black54),
          ),
          if (kpis.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                for (final kpi in kpis)
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.black26),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          kpi.$1,
                          style: const TextStyle(
                            fontSize: 10,
                            color: Colors.black54,
                          ),
                        ),
                        Text(
                          kpi.$2,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black87,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          if (settings.chartPlacement == 'inline') ..._chartWidgets(),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final minimumWidth = columns.length >= 8
                  ? columns.length * 130.0
                  : constraints.maxWidth;
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: constraints.maxWidth < minimumWidth
                      ? minimumWidth
                      : constraints.maxWidth,
                  child: _table(),
                ),
              );
            },
          ),
          if (tableNote != null) ...[
            const SizedBox(height: 9),
            Text(
              tableNote!,
              style: const TextStyle(fontSize: 10, color: Colors.black54),
            ),
          ],
          for (final extra in extraTables) ...[
            const Divider(color: Colors.black54, height: 32),
            Text(
              extra.title,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: Colors.black87,
              ),
            ),
            const SizedBox(height: 8),
            if (extra.rows.isEmpty)
              const Text('No items.', style: TextStyle(color: Colors.black54))
            else
              Table(
                border: TableBorder.all(color: Colors.black26),
                children: [
                  TableRow(
                    decoration: const BoxDecoration(color: Color(0xFFEEEEEE)),
                    children: [
                      for (final heading in extra.columns)
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(
                            heading,
                            style: const TextStyle(
                              color: Colors.black87,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  for (var index = 0; index < extra.rows.length; index++)
                    TableRow(
                      decoration: BoxDecoration(
                        color: reportPreviewRowColor(index),
                      ),
                      children: [
                        for (final cell in extra.rows[index])
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(
                              cell,
                              style: const TextStyle(
                                color: Colors.black87,
                                fontSize: 11,
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            if (extra.note != null) ...[
              const SizedBox(height: 8),
              Text(extra.note!, style: const TextStyle(color: Colors.black54)),
            ],
          ],
          if (settings.footerNote.trim().isNotEmpty) ...[
            const Divider(color: Colors.black54, height: 32),
            Text(
              settings.footerNote,
              style: const TextStyle(fontSize: 10, color: Colors.black54),
            ),
          ],
          if (settings.chartPlacement == 'separate' && _charts.isNotEmpty) ...[
            const Divider(color: Colors.black54, height: 32),
            ..._chartWidgets(),
          ],
        ],
      ),
    ),
  );
}

List<ReportChartSection> _enabledCharts(
  ReportPresentationSettings settings,
  String? chartTitle,
  List<ReportBarItem> chartItems,
  List<ReportChartSection> chartSections,
) => !settings.chartsEnabled
    ? const []
    : [
        if (chartItems.isNotEmpty)
          ReportChartSection(
            title: chartTitle ?? 'Chart summary',
            items: chartItems,
          ),
        ...chartSections,
      ];

List<pw.Widget> _pdfChartWidgets(List<ReportChartSection> sections) => [
  for (final section in sections) ...[
    pw.SizedBox(height: 14),
    pw.Text(section.title, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
    pw.SizedBox(height: 7),
    for (final item in section.items) ...[
      pw.Row(
        children: [
          pw.Expanded(child: pw.Text(item.label)),
          pw.Text(item.valueLabel),
        ],
      ),
      pw.SizedBox(height: 3),
      pw.LinearProgressIndicator(value: item.fraction.clamp(0.0, 1.0)),
      pw.SizedBox(height: 7),
    ],
  ],
];

Future<pw.MemoryImage?> reportPdfLogo(bool showLogo) async {
  if (!showLogo) return null;
  try {
    return pw.MemoryImage(await _reportLogoArtwork);
  } catch (_) {
    return null;
  }
}

Future<Uri?> exportReportPdf({
  required String filePrefix,
  required String title,
  required String subtitle,
  required List<(String, String)> kpis,
  required List<String> tableHeaders,
  required List<List<String>> tableRows,
  List<String>? totalRow,
  List<String>? balanceRow,
  bool balanceIsLoss = false,
  String? tableNote,
  List<ReportExtraTable> extraTables = const [],
  String? chartTitle,
  List<ReportBarItem> chartItems = const [],
  List<ReportChartSection> chartSections = const [],
  PdfPageFormat pageFormat = PdfPageFormat.a4,
}) async {
  final settings = await ReportPresentationSettings.load();
  final logo = await reportPdfLogo(settings.showLogo);
  final charts = _enabledCharts(
    settings,
    chartTitle,
    chartItems,
    chartSections,
  );
  final titleText = settings.displayTitle;
  final table = tableRows.isNotEmpty || totalRow != null || balanceRow != null
      // ignore: deprecated_member_use
      ? pw.Table.fromTextArray(
          headers: tableHeaders,
          data: [...tableRows, ?totalRow, ?balanceRow],
          cellDecoration: (index, cell, row) {
            if (totalRow != null && row == tableRows.length + 1) {
              return const pw.BoxDecoration(color: PdfColors.grey200);
            }
            if (balanceRow != null &&
                row == tableRows.length + (totalRow == null ? 1 : 2)) {
              return pw.BoxDecoration(
                color: balanceIsLoss ? PdfColors.red100 : PdfColors.green100,
              );
            }
            return const pw.BoxDecoration();
          },
          headerStyle: pw.TextStyle(
            fontWeight: pw.FontWeight.bold,
            fontSize: 9,
          ),
          cellStyle: const pw.TextStyle(fontSize: 9),
          border: pw.TableBorder.all(color: PdfColors.grey400),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
          rowDecoration: pw.BoxDecoration(color: reportPdfRowColor(0)),
          oddRowDecoration: pw.BoxDecoration(color: reportPdfRowColor(1)),
        )
      : pw.Text('No table records.');
  final header = <pw.Widget>[
    pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        if (logo != null) ...[reportPdfLogoBadge(logo), pw.SizedBox(width: 12)],
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                titleText,
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              if (settings.headerSubtitle.trim().isNotEmpty)
                pw.Text(
                  settings.headerSubtitle,
                  style: const pw.TextStyle(fontSize: 10),
                ),
            ],
          ),
        ),
      ],
    ),
    pw.SizedBox(height: 3),
    pw.Text(
      title.toUpperCase(),
      style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
    ),
    pw.Divider(color: PdfColors.grey600),
    pw.Text(subtitle, style: const pw.TextStyle(fontSize: 11)),
    pw.SizedBox(height: 14),
  ];
  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: pageFormat,
      build: (context) => [
        ...header,
        if (kpis.isNotEmpty) ...[
          pw.Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              for (final kpi in kpis)
                pw.Container(
                  padding: const pw.EdgeInsets.all(8),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey400),
                    borderRadius: pw.BorderRadius.circular(4),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(kpi.$1, style: const pw.TextStyle(fontSize: 9)),
                      pw.Text(
                        kpi.$2,
                        style: pw.TextStyle(
                          fontSize: 12,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          pw.SizedBox(height: 16),
        ],
        if (settings.chartPlacement == 'inline') ..._pdfChartWidgets(charts),
        table,
        if (tableNote != null) ...[
          pw.SizedBox(height: 9),
          pw.Text(
            tableNote,
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
          ),
        ],
        for (final extra in extraTables) ...[
          pw.SizedBox(height: 14),
          pw.Divider(),
          pw.Text(
            extra.title,
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 7),
          if (extra.rows.isEmpty)
            pw.Text('No items.')
          else
            // ignore: deprecated_member_use
            pw.Table.fromTextArray(
              headers: extra.columns,
              data: extra.rows,
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.grey200,
              ),
              rowDecoration: pw.BoxDecoration(color: reportPdfRowColor(0)),
              oddRowDecoration: pw.BoxDecoration(color: reportPdfRowColor(1)),
              border: pw.TableBorder.all(color: PdfColors.grey400),
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 9,
              ),
              cellStyle: const pw.TextStyle(fontSize: 9),
            ),
          if (extra.note != null) ...[
            pw.SizedBox(height: 7),
            pw.Text(extra.note!, style: const pw.TextStyle(fontSize: 8)),
          ],
        ],
        if (settings.footerNote.trim().isNotEmpty) ...[
          pw.SizedBox(height: 14),
          pw.Divider(),
          pw.Text(settings.footerNote, style: const pw.TextStyle(fontSize: 9)),
        ],
        if (settings.chartPlacement == 'separate' && charts.isNotEmpty) ...[
          pw.Divider(color: PdfColors.grey600),
          ..._pdfChartWidgets(charts),
        ],
      ],
    ),
  );

  final stamp = DateTime.now().millisecondsSinceEpoch;
  return FilePicker.saveFile(
    dialogTitle: 'Save report PDF',
    fileName: '${filePrefix}_$stamp.pdf',
    bytes: await doc.save(),
    mimeType: 'application/pdf',
  );
}
