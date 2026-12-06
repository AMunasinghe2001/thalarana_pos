import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../accounts/data/business_report.dart';
import '../../../accounts/presentation/business_date_controls.dart';
import '../../../inventory/data/inventory_repository.dart';
import 'report_widgets.dart';

String wastageReasonLabel(String reason) => switch (reason) {
  'damaged' => 'Damaged',
  'expired' => 'Expired',
  'lost' => 'Lost / missing',
  _ => 'Other',
};

class WastageReportPage extends StatefulWidget {
  const WastageReportPage({super.key, this.repository});
  final InventoryRepository? repository;

  @override
  State<WastageReportPage> createState() => WastageReportPageState();
}

class WastageReportPageState extends State<WastageReportPage> {
  late final InventoryRepository _repo =
      widget.repository ?? InventoryRepository(Supabase.instance.client);
  ReportPeriod _period = ReportPeriod.day;
  late ReportRange _range = ReportRange.forPeriod(
    ReportPeriod.day,
    BusinessDate.today(),
  );
  List<WastageLine> _lines = const [];
  bool _loading = true;
  bool _hasLoaded = false;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    final request = ++_request;
    final range = _range;
    setState(() {
      _loading = !_hasLoaded;
      _error = null;
    });
    try {
      final rows = await _repo.fetchWastage(range);
      if (!mounted || request != _request) return;
      setState(() {
        _lines = rows;
        _hasLoaded = true;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = 'Could not load wastage report: $error';
        _loading = false;
      });
    }
  }

  WastageSummary get _summary => WastageSummary.fromLines(_lines);

  List<List<String>> get _rows => [
    for (final line in _lines)
      [
        BusinessDate.iso(BusinessDate.today(line.createdAt)),
        line.itemName,
        wastageReasonLabel(line.reason),
        '${line.quantity}',
        line.currentUnitCost == null
            ? 'Cost unavailable'
            : money((line.currentUnitCost! * 100).round()),
        line.estimatedCostCents == null
            ? 'N/A'
            : money(line.estimatedCostCents!),
        line.note.isEmpty ? '-' : line.note,
      ],
  ];

  List<ReportBarItem> get _chartItems {
    final summary = _summary;
    final max = summary.unitsByReason.values.fold<int>(
      1,
      (value, units) => units > value ? units : value,
    );
    return [
      for (final entry in summary.unitsByReason.entries)
        ReportBarItem(
          label: wastageReasonLabel(entry.key),
          valueLabel: '${entry.value} units',
          fraction: entry.value / max,
          color: Colors.deepOrangeAccent,
        ),
    ];
  }

  ReportExtraTable get _reasonTable {
    final summary = _summary;
    return ReportExtraTable(
      title: 'Wastage by Reason',
      columns: const [
        'Reason',
        'Units',
        'Known Cost Estimate',
        'Cost Unknown Units',
      ],
      rows: [
        for (final reason in const ['damaged', 'expired', 'lost', 'other'])
          [
            wastageReasonLabel(reason),
            '${summary.unitsByReason[reason] ?? 0}',
            money(summary.knownCostByReason[reason] ?? 0),
            '${summary.unknownUnitsByReason[reason] ?? 0}',
          ],
      ],
    );
  }

  static const _costNote =
      'Cost is estimated using the item’s current known unit cost. Historical adjustment cost was not stored; N/A means no current cost is known.';

  Future<void> _export() async {
    final summary = _summary;
    final path = await exportReportPdf(
      filePrefix: 'wastage_report',
      title: 'Stock Wastage Report',
      subtitle:
          'Period: ${BusinessDate.iso(_range.start)} to ${BusinessDate.iso(_range.end)}',
      kpis: [
        ('Removed Units', '${summary.totalUnits}'),
        ('Known Cost Estimate', money(summary.knownCostCents)),
        ('Cost Unknown Units', '${summary.unknownCostUnits}'),
      ],
      tableHeaders: const [
        'Date',
        'Item',
        'Reason',
        'Qty',
        'Unit Cost Est.',
        'Cost Est.',
        'Note',
      ],
      tableRows: _rows,
      totalRow: [
        '',
        'Total',
        '',
        '${summary.totalUnits}',
        '',
        money(summary.knownCostCents),
        '',
      ],
      tableNote: _costNote,
      chartTitle: 'Wastage by Reason',
      chartItems: _chartItems,
      extraTables: [_reasonTable],
      pageFormat: PdfPageFormat.a4.landscape,
    );
    if (path == null || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('PDF saved: $path')));
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Stock Wastage Report',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                ),
              ),
              FilledButton.icon(
                onPressed: _loading || _error != null ? null : _export,
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('Export PDF'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          BusinessDateControls(
            period: _period,
            range: _range,
            onChanged: (period, range) {
              setState(() {
                _period = period;
                _range = range;
              });
              refresh();
            },
          ),
          const SizedBox(height: 18),
          if (_loading && !_hasLoaded)
            const Center(child: CircularProgressIndicator())
          else if (_error != null && !_hasLoaded)
            Text(_error!, style: const TextStyle(color: Colors.orangeAccent))
          else
            ReportPaperPreview(
              reportTitle: 'Stock Wastage Report',
              subtitle:
                  'Period: ${BusinessDate.iso(_range.start)} to ${BusinessDate.iso(_range.end)}',
              kpis: [
                ('Removed Units', '${summary.totalUnits}'),
                ('Known Cost Estimate', money(summary.knownCostCents)),
                ('Cost Unknown Units', '${summary.unknownCostUnits}'),
              ],
              columns: const [
                'Date',
                'Item',
                'Reason',
                'Qty',
                'Unit Cost Est.',
                'Cost Est.',
                'Note',
              ],
              rows: _rows,
              totalRow: [
                '',
                'Total',
                '',
                '${summary.totalUnits}',
                '',
                money(summary.knownCostCents),
                '',
              ],
              tableNote: _costNote,
              chartTitle: 'Wastage by Reason',
              chartItems: _chartItems,
              extraTables: [_reasonTable],
            ),
        ],
      ),
    );
  }
}
