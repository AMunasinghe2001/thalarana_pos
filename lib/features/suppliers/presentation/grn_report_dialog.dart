import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../admin/presentation/reports/report_widgets.dart';
import '../data/grn_repository.dart';

/// Full-page GRN sub-report within the Admin Reports workspace.
class GrnStockReportPage extends StatefulWidget {
  const GrnStockReportPage({super.key, this.navigation, this.subPage = false});
  final Widget? navigation;
  final bool subPage;

  @override
  State<GrnStockReportPage> createState() => GrnStockReportPageState();
}

class GrnStockReportPageState extends State<GrnStockReportPage> {
  late final _repo = GrnRepository(Supabase.instance.client);
  late Future<List<Map<String, dynamic>>> _history = _repo.history();
  String? _selectedId, _error;
  List<Map<String, dynamic>> _lines = const [];
  bool _loadingLines = false;

  String _money(int cents) =>
      '${cents < 0 ? '-' : ''}Rs. ${cents.abs() ~/ 100}.${(cents.abs() % 100).toString().padLeft(2, '0')}';

  ({int units, int cost, int? retail, int? profit, int missing}) _costTotals() {
    var units = 0, cost = 0, retail = 0, missing = 0;
    for (final line in _lines) {
      final resolved = getEffectiveUnitCost(line);
      if (resolved == null) {
        missing++;
        units += (line['received_quantity'] as num?)?.toInt() ?? 0;
        continue;
      }
      units += resolved.totalUnits;
      cost += resolved.lineCostCents;
      if (resolved.batchRetailCents == null) {
        missing++;
      } else {
        retail += resolved.batchRetailCents!;
      }
    }
    return (
      units: units,
      cost: cost,
      retail: missing == 0 ? retail : null,
      profit: missing == 0 ? retail - cost : null,
      missing: missing,
    );
  }

  void refresh() {
    setState(() {
      _history = _repo.history();
    });
  }

  String _date(Object? value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    return date == null
        ? '-'
        : '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  String _supplier(Map<String, dynamic> row) =>
      ((row['purchase'] as Map?)?['supplier'] as Map?)?['name']?.toString() ??
      'Supplier unavailable';

  String _invoice(Map<String, dynamic> row) =>
      ((row['purchase'] as Map?)?['supplier_invoice']
              ?.toString()
              .trim()
              .isNotEmpty ??
          false)
      ? (row['purchase'] as Map)['supplier_invoice'].toString()
      : '-';

  Future<void> _select(Map<String, dynamic> row) async {
    setState(() {
      _selectedId = row['id'] as String;
      _loadingLines = true;
      _error = null;
    });
    try {
      final lines = await _repo.lines(_selectedId!);
      if (mounted && _selectedId == row['id']) {
        setState(() => _lines = lines);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not load GRN lines: $error');
      }
    } finally {
      if (mounted && _selectedId == row['id']) {
        setState(() => _loadingLines = false);
      }
    }
  }

  Future<Uint8List> _pdf(Map<String, dynamic> grn) async {
    final settings = await ReportPresentationSettings.load();
    final logo = await reportPdfLogo(settings.showLogo);
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        build: (_) => [
          pw.Row(
            children: [
              if (logo != null) ...[
                reportPdfLogoBadge(logo),
                pw.SizedBox(width: 12),
              ],
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    settings.displayTitle,
                    style: pw.TextStyle(
                      fontSize: 20,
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
            ],
          ),
          pw.Text(
            'GOODS RECEIVED NOTE / STOCK IN',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.Divider(),
          pw.Wrap(
            spacing: 25,
            runSpacing: 5,
            children: [
              pw.Text('GRN No: ${grn['grn_number']}'),
              pw.Text('Received: ${_date(grn['received_at'])}'),
              pw.Text('Supplier: ${_supplier(grn)}'),
              pw.Text('PO No: ${grn['po_number'] ?? '-'}'),
              pw.Text('Invoice: ${_invoice(grn)}'),
              pw.Text('Received by: ${grn['receiver_name'] ?? '-'}'),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.Table.fromTextArray(
            headers: const [
              'Item',
              'Received',
              'Accepted',
              'Damaged',
              'Short',
              'Batch',
              'Expiry',
              'Status',
              'Unit Cost',
              'Batch Profit',
            ],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            rowDecoration: pw.BoxDecoration(color: reportPdfRowColor(0)),
            oddRowDecoration: pw.BoxDecoration(color: reportPdfRowColor(1)),
            data: _lines.map((line) {
              final item = line['purchase_item'] as Map?;
              final costing = getEffectiveUnitCost(line);
              return [
                item?['description']?.toString() ?? '-',
                '${line['received_quantity'] ?? 0}',
                '${line['accepted_quantity'] ?? 0}',
                '${line['damaged_quantity'] ?? 0}',
                '${line['short_quantity'] ?? 0}',
                line['batch_number']?.toString() ?? '',
                _date(line['expiry_date']),
                line['quality_status']?.toString() ?? 'accepted',
                costing == null
                    ? 'Cost missing'
                    : 'Rs. ${costing.effectiveUnitCost.toStringAsFixed(2)}',
                costing?.expectedBatchProfitCents == null
                    ? 'N/A'
                    : _money(costing!.expectedBatchProfitCents!),
              ];
            }).toList(),
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            'Batch summary · ${_costTotals().units} units · Purchase cost ${_money(_costTotals().cost)} · Expected retail ${_costTotals().retail == null ? 'N/A' : _money(_costTotals().retail!)} · Expected profit ${_costTotals().profit == null ? 'N/A' : _money(_costTotals().profit!)}',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          if (_costTotals().missing > 0)
            pw.Text(
              '${_costTotals().missing} line(s) lack cost or selling price.',
            ),
          pw.SizedBox(height: 14),
          pw.Text(
            'Quality / condition note',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(
            (grn['quality_note']?.toString().trim().isNotEmpty ?? false)
                ? grn['quality_note'].toString()
                : 'No note recorded.',
          ),
          if (settings.footerNote.trim().isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Divider(),
            pw.Text(
              settings.footerNote,
              style: const pw.TextStyle(fontSize: 9),
            ),
          ],
        ],
      ),
    );
    return doc.save();
  }

  Future<void> _export(Map<String, dynamic> grn) async {
    final path = await FilePicker.saveFile(
      dialogTitle: 'Save GRN PDF',
      fileName: 'GRN-${grn['grn_number']}.pdf',
      bytes: await _pdf(grn),
      mimeType: 'application/pdf',
    );
    if (mounted && path != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('PDF saved to $path')));
    }
  }

  Widget _preview(Map<String, dynamic> grn) => ValueListenableBuilder<int>(
    valueListenable: ReportPresentationSettings.revision,
    builder: (context, version, child) =>
        FutureBuilder<ReportPresentationSettings>(
          future: ReportPresentationSettings.load(),
          builder: (context, snapshot) => _previewContent(
            grn,
            snapshot.data ?? const ReportPresentationSettings(),
          ),
        ),
  );

  Widget _previewContent(
    Map<String, dynamic> grn,
    ReportPresentationSettings settings,
  ) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
    ),
    child: DefaultTextStyle(
      style: const TextStyle(color: Color(0xFF17211B)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (settings.showLogo) ...[
                const ReportHeaderLogo(),
                const SizedBox(width: 12),
              ],
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    settings.displayTitle,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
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
            ],
          ),
          const Text(
            'GOODS RECEIVED NOTE / STOCK IN',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const Divider(height: 24, color: Color(0xFF17211B)),
          Wrap(
            spacing: 24,
            runSpacing: 6,
            children: [
              Text('GRN No: ${grn['grn_number']}'),
              Text('Received: ${_date(grn['received_at'])}'),
              Text('Supplier: ${_supplier(grn)}'),
              Text('PO No: ${grn['po_number'] ?? '-'}'),
              Text('Invoice: ${_invoice(grn)}'),
              Text('Received by: ${grn['receiver_name'] ?? '-'}'),
            ],
          ),
          const SizedBox(height: 18),
          Table(
            border: TableBorder.all(color: const Color(0xFF9BA59E)),
            columnWidths: const {0: FlexColumnWidth(2.5)},
            children: [
              const TableRow(
                decoration: BoxDecoration(color: Color(0xFFE5E9E5)),
                children: [
                  _Cell('Item', bold: true),
                  _Cell('Received', bold: true),
                  _Cell('Accepted', bold: true),
                  _Cell('Damaged', bold: true),
                  _Cell('Short', bold: true),
                  _Cell('Batch', bold: true),
                  _Cell('Expiry', bold: true),
                  _Cell('Status', bold: true),
                  _Cell('Unit Cost', bold: true),
                  _Cell('Batch Profit', bold: true),
                ],
              ),
              ..._lines.asMap().entries.map((entry) {
                final line = entry.value;
                final item = line['purchase_item'] as Map?;
                final costing = getEffectiveUnitCost(line);
                return TableRow(
                  decoration: BoxDecoration(
                    color: reportPreviewRowColor(entry.key),
                  ),
                  children: [
                    _Cell(item?['description']?.toString() ?? '-'),
                    _Cell('${line['received_quantity'] ?? 0}'),
                    _Cell('${line['accepted_quantity'] ?? 0}'),
                    _Cell('${line['damaged_quantity'] ?? 0}'),
                    _Cell('${line['short_quantity'] ?? 0}'),
                    _Cell(
                      line['batch_number']?.toString().isEmpty ?? true
                          ? '-'
                          : line['batch_number'].toString(),
                    ),
                    _Cell(_date(line['expiry_date'])),
                    _Cell(line['quality_status']?.toString() ?? 'accepted'),
                    _Cell(
                      costing == null
                          ? 'Cost missing'
                          : 'Rs. ${costing.effectiveUnitCost.toStringAsFixed(2)}',
                    ),
                    _Cell(
                      costing?.expectedBatchProfitCents == null
                          ? 'N/A'
                          : _money(costing!.expectedBatchProfitCents!),
                    ),
                  ],
                );
              }),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Batch summary · ${_costTotals().units} units · Purchase cost ${_money(_costTotals().cost)} · Expected retail ${_costTotals().retail == null ? 'N/A' : _money(_costTotals().retail!)} · Expected profit ${_costTotals().profit == null ? 'N/A' : _money(_costTotals().profit!)}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          if (_costTotals().missing > 0)
            Text(
              '${_costTotals().missing} line(s) lack cost or selling price.',
            ),
          const SizedBox(height: 18),
          const Text(
            'Quality / condition note',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          Text(
            (grn['quality_note']?.toString().trim().isNotEmpty ?? false)
                ? grn['quality_note'].toString()
                : 'No note recorded.',
          ),
          if (settings.footerNote.trim().isNotEmpty) ...[
            const Divider(height: 28, color: Color(0xFF17211B)),
            Text(
              settings.footerNote,
              style: const TextStyle(fontSize: 10, color: Colors.black54),
            ),
          ],
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.pos,
    child: LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 900;
        return Padding(
          padding: EdgeInsets.all(wide ? 24 : 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.navigation != null) ...[
                widget.navigation!,
                const SizedBox(height: 18),
              ],
              if (!widget.subPage) ...[
                const Text(
                  'Reports',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 5),
                const Text(
                  'Operational reports and printable records',
                  style: TextStyle(color: Color(0xFF99A69B)),
                ),
                const SizedBox(height: 20),
              ],
              Expanded(
                child: FutureBuilder<List<Map<String, dynamic>>>(
                  future: _history,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Center(
                        child: Text('Could not load GRNs: ${snapshot.error}'),
                      );
                    }
                    final rows = snapshot.data ?? const [];
                    if (rows.isEmpty) {
                      return const Center(
                        child: Text(
                          'No goods received notes have been recorded yet.',
                        ),
                      );
                    }
                    final selected = rows
                        .where((row) => row['id'] == _selectedId)
                        .cast<Map<String, dynamic>>()
                        .firstOrNull;
                    final menu = Container(
                      width: wide ? 300 : null,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.posPanel,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const ListTile(
                            leading: Icon(
                              Icons.inventory_2_outlined,
                              color: AppTheme.posGreen,
                            ),
                            title: Text(
                              'GRN Stock Report',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            subtitle: Text('Goods received / stock in'),
                          ),
                          const Divider(),
                          const Padding(
                            padding: EdgeInsets.all(8),
                            child: Text(
                              'SELECT A GRN',
                              style: TextStyle(
                                fontSize: 11,
                                color: Color(0xFF99A69B),
                              ),
                            ),
                          ),
                          Expanded(
                            child: ListView.separated(
                              itemCount: rows.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, index) {
                                final row = rows[index];
                                return ListTile(
                                  selected: row['id'] == _selectedId,
                                  title: Text('GRN #${row['grn_number']}'),
                                  subtitle: Text(
                                    '${_supplier(row)}\n${_date(row['received_at'])} · PO ${row['po_number'] ?? '-'}',
                                  ),
                                  isThreeLine: true,
                                  onTap: () => _select(row),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    );
                    final detail = _selectedId == null
                        ? const Center(
                            child: Text(
                              'Select a GRN to see the report preview.',
                            ),
                          )
                        : _loadingLines
                        ? const Center(child: CircularProgressIndicator())
                        : _error != null
                        ? Center(child: Text(_error!))
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'GRN Stock Report · #${selected!['grn_number']}',
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  FilledButton.icon(
                                    onPressed: () => _export(selected),
                                    icon: const Icon(
                                      Icons.picture_as_pdf_outlined,
                                    ),
                                    label: const Text('Export PDF'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Expanded(
                                child: SingleChildScrollView(
                                  child: _preview(selected),
                                ),
                              ),
                            ],
                          );
                    return wide
                        ? Row(
                            children: [
                              menu,
                              const SizedBox(width: 18),
                              Expanded(child: detail),
                            ],
                          )
                        : Column(
                            children: [
                              SizedBox(height: 250, child: menu),
                              const SizedBox(height: 14),
                              Expanded(child: detail),
                            ],
                          );
                  },
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _Cell extends StatelessWidget {
  const _Cell(this.text, {this.bold = false});
  final String text;
  final bool bold;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(7),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontWeight: bold ? FontWeight.w800 : FontWeight.w400,
      ),
    ),
  );
}
