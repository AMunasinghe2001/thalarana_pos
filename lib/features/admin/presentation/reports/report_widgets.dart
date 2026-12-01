import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../core/theme/app_theme.dart';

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
      color: AppTheme.posPanel,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Colors.white.withValues(alpha: .06)),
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
      color: AppTheme.posPanel,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Colors.white.withValues(alpha: .06)),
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
              backgroundColor: Colors.white.withValues(alpha: .06),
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
      color: AppTheme.posPanel,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Colors.white.withValues(alpha: .06)),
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
                for (final row in rows)
                  DataRow(
                    cells: [for (final cell in row) DataCell(Text(cell))],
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

class ReportPaperPreview extends StatelessWidget {
  const ReportPaperPreview({
    super.key,
    required this.reportTitle,
    required this.subtitle,
    required this.kpis,
    required this.columns,
    required this.rows,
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
  final String? chartTitle;
  final List<ReportBarItem> chartItems;
  final List<ReportChartSection> chartSections;
  final String emptyText;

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
          const Text(
            'THALARANA RESTAURANT',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Colors.black87,
            ),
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
              spacing: 20,
              runSpacing: 8,
              children: [
                for (final kpi in kpis)
                  RichText(
                    text: TextSpan(
                      style: const TextStyle(
                        color: Colors.black87,
                        fontSize: 12,
                      ),
                      children: [
                        TextSpan(
                          text: '${kpi.$1}: ',
                          style: const TextStyle(color: Colors.black54),
                        ),
                        TextSpan(
                          text: kpi.$2,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          for (final section in [
            if (chartItems.isNotEmpty)
              ReportChartSection(
                title: chartTitle ?? 'Chart summary',
                items: chartItems,
              ),
            ...chartSections,
          ]) ...[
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
          const SizedBox(height: 16),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                emptyText,
                style: const TextStyle(color: Colors.black54),
              ),
            )
          else
            Table(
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
                for (final row in rows)
                  TableRow(
                    children: [
                      for (final cell in row)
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
              ],
            ),
        ],
      ),
    ),
  );
}

Future<String> exportReportPdf({
  required String filePrefix,
  required String title,
  required String subtitle,
  required List<(String, String)> kpis,
  required List<String> tableHeaders,
  required List<List<String>> tableRows,
  String? chartTitle,
  List<ReportBarItem> chartItems = const [],
  List<ReportChartSection> chartSections = const [],
}) async {
  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      build: (context) => [
        pw.Text(
          title,
          style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 4),
        pw.Text(subtitle, style: const pw.TextStyle(fontSize: 11)),
        pw.SizedBox(height: 14),
        if (kpis.isNotEmpty) ...[
          pw.Wrap(
            spacing: 12,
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
        for (final section in [
          if (chartItems.isNotEmpty)
            ReportChartSection(
              title: chartTitle ?? 'Chart summary',
              items: chartItems,
            ),
          ...chartSections,
        ]) ...[
          pw.Text(
            section.title,
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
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
          pw.SizedBox(height: 10),
        ],
        if (tableRows.isNotEmpty)
          // ignore: deprecated_member_use
          pw.Table.fromTextArray(
            headers: tableHeaders,
            data: tableRows,
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 9,
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
          )
        else
          pw.Text('No table records.'),
      ],
    ),
  );

  final dir = await getApplicationDocumentsDirectory();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final file = File(
    '${dir.path}${Platform.pathSeparator}${filePrefix}_$stamp.pdf',
  );
  await file.writeAsBytes(await doc.save());
  return file.path;
}
