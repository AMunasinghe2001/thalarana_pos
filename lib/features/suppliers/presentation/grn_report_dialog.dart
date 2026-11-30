import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_theme.dart';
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
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (_) => [
          pw.Text(
            'THALARANA RESTAURANT',
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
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
            ],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            data: _lines.map((line) {
              final item = line['purchase_item'] as Map?;
              return [
                item?['description']?.toString() ?? '-',
                '${line['received_quantity'] ?? 0}',
                '${line['accepted_quantity'] ?? 0}',
                '${line['damaged_quantity'] ?? 0}',
                '${line['short_quantity'] ?? 0}',
                line['batch_number']?.toString() ?? '',
                _date(line['expiry_date']),
                line['quality_status']?.toString() ?? 'accepted',
              ];
            }).toList(),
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
        ],
      ),
    );
    return doc.save();
  }

  Future<void> _export(Map<String, dynamic> grn) async {
    final folder =
        await getDownloadsDirectory() ??
        await getApplicationDocumentsDirectory();
    final file = File(
      '${folder.path}${Platform.pathSeparator}GRN-${grn['grn_number']}.pdf',
    );
    await file.writeAsBytes(await _pdf(grn), flush: true);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('PDF saved to ${file.path}')));
    }
  }

  Widget _preview(Map<String, dynamic> grn) => Container(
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
          const Text(
            'THALARANA RESTAURANT',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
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
                  _Cell('Batch', bold: true),
                  _Cell('Expiry', bold: true),
                  _Cell('Status', bold: true),
                ],
              ),
              ..._lines.map((line) {
                final item = line['purchase_item'] as Map?;
                return TableRow(
                  children: [
                    _Cell(item?['description']?.toString() ?? '-'),
                    _Cell('${line['received_quantity'] ?? 0}'),
                    _Cell('${line['accepted_quantity'] ?? 0}'),
                    _Cell(
                      line['batch_number']?.toString().isEmpty ?? true
                          ? '-'
                          : line['batch_number'].toString(),
                    ),
                    _Cell(_date(line['expiry_date'])),
                    _Cell(line['quality_status']?.toString() ?? 'accepted'),
                  ],
                );
              }),
            ],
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
