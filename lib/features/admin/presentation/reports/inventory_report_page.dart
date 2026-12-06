import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../accounts/data/business_report.dart';
import '../../../inventory/data/inventory_repository.dart';
import '../../data/admin_profile_repository.dart';
import 'report_widgets.dart';

typedef InventoryValuationTotals = ({
  int quantity,
  int costCents,
  int knownCostCents,
  int estimatedCostCents,
  int knownQuantity,
  int estimatedQuantity,
  int retailCents,
  int costUnknownQuantity,
  int? expectedProfitCents,
});

InventoryValuationTotals inventoryValuationTotals(
  Iterable<StockValuationLine> lines,
) {
  var quantity = 0;
  var costCents = 0;
  var knownCostCents = 0;
  var estimatedCostCents = 0;
  var knownQuantity = 0;
  var estimatedQuantity = 0;
  var retailCents = 0;
  var costUnknownQuantity = 0;
  var expectedProfitCents = 0;
  for (final line in lines) {
    quantity += line.stockQuantity;
    costCents += (line.costValue * 100).round();
    knownCostCents += (line.knownCostValue * 100).round();
    estimatedCostCents += (line.estimatedCostValue * 100).round();
    knownQuantity += line.costKnownQuantity;
    estimatedQuantity += line.costEstimatedQuantity;
    retailCents += (line.retailValue * 100).round();
    costUnknownQuantity += line.costUnknownQuantity;
    if (line.expectedProfitOnStock != null) {
      expectedProfitCents += (line.expectedProfitOnStock! * 100).round();
    }
  }
  return (
    quantity: quantity,
    costCents: costCents,
    knownCostCents: knownCostCents,
    estimatedCostCents: estimatedCostCents,
    knownQuantity: knownQuantity,
    estimatedQuantity: estimatedQuantity,
    retailCents: retailCents,
    costUnknownQuantity: costUnknownQuantity,
    expectedProfitCents: costUnknownQuantity == 0 ? expectedProfitCents : null,
  );
}

String inventoryStockStatus(int quantity, int lowStockThreshold) {
  if (quantity <= 0) return 'Sold out';
  if (quantity <= lowStockThreshold) return 'Low stock';
  return 'In stock';
}

String inventoryCostStatus(StockValuationLine line) {
  if (line.stockQuantity == 0) return 'No stock';
  if (!line.costSourceBreakdownAvailable) {
    if (line.costEstimatedQuantity == 0) return 'Unknown';
    return line.costUnknownQuantity == 0
        ? 'Estimated (source unverified)'
        : 'Estimated ${line.costEstimatedQuantity} / Missing ${line.costUnknownQuantity}';
  }
  if (line.costUnknownQuantity == line.stockQuantity) return 'Unknown';
  if (line.costKnownQuantity == line.stockQuantity) return 'Known (linked GRN)';
  if (line.costHistoryQuantity == line.stockQuantity) {
    return 'Estimated (latest purchase)';
  }
  if (line.costDefaultQuantity == line.stockQuantity) {
    return 'Estimated (default cost)';
  }
  return [
    if (line.costKnownQuantity > 0) 'Known ${line.costKnownQuantity}',
    if (line.costHistoryQuantity > 0) 'Est. latest ${line.costHistoryQuantity}',
    if (line.costDefaultQuantity > 0)
      'Est. default ${line.costDefaultQuantity}',
    if (line.costUnknownQuantity > 0) 'Missing ${line.costUnknownQuantity}',
  ].join(' / ');
}

List<List<String>> inventoryValuationTableRows(
  Iterable<StockValuationLine> lines,
  int lowStockThreshold,
) => [
  for (final line in lines)
    [
      line.itemName,
      '${line.stockQuantity}',
      line.effectiveUnitCost == null
          ? 'N/A'
          : '${line.costEstimatedQuantity > 0 ? 'Est. ' : ''}Rs. ${line.effectiveUnitCost!.toStringAsFixed(2)}',
      line.unitProfit == null
          ? 'N/A'
          : '${line.costEstimatedQuantity > 0 ? 'Est. ' : ''}Rs. ${line.unitProfit!.toStringAsFixed(2)}',
      line.costUnknownQuantity == 0
          ? line.costEstimatedQuantity > 0
                ? '${money((line.costValue * 100).round())} incl. est.'
                : money((line.costValue * 100).round())
          : line.costKnownQuantity + line.costEstimatedQuantity == 0
          ? 'Cost missing'
          : '${money((line.costValue * 100).round())} resolved',
      money((line.retailValue * 100).round()),
      line.expectedProfitOnStock == null
          ? 'N/A'
          : money((line.expectedProfitOnStock! * 100).round()),
      inventoryStockStatus(line.stockQuantity, lowStockThreshold),
      inventoryCostStatus(line),
    ],
];

List<ReportBarItem> inventoryStockValueChartItems(
  Iterable<StockValuationLine> lines,
) {
  final ranked = [...lines]
    ..sort((a, b) => b.retailValue.compareTo(a.retailValue));
  final top = ranked.take(6).toList(growable: false);
  final maximum = top.isEmpty ? 0 : top.first.retailValue;
  return [
    for (final line in top)
      ReportBarItem(
        label: '${line.itemName} (${line.stockQuantity})',
        valueLabel: money((line.retailValue * 100).round()),
        fraction: maximum <= 0 ? 0 : line.retailValue / maximum,
      ),
  ];
}

class InventoryReportPage extends StatefulWidget {
  const InventoryReportPage({super.key, this.initialLowStockOnly = false});
  final bool initialLowStockOnly;

  @override
  State<InventoryReportPage> createState() => InventoryReportPageState();
}

class InventoryReportPageState extends State<InventoryReportPage> {
  static const _columns = [
    'Item',
    'Stock Qty',
    'Unit Cost',
    'Unit Profit',
    'Cost Value',
    'Retail Value',
    'Stock Profit',
    'Stock Status',
    'Cost Status',
  ];
  late bool _lowStockOnly = widget.initialLowStockOnly;

  @override
  void didUpdateWidget(covariant InventoryReportPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialLowStockOnly != widget.initialLowStockOnly) {
      setState(() => _lowStockOnly = widget.initialLowStockOnly);
    }
  }

  bool _loading = true;
  bool _hasLoaded = false;
  String? _error;
  int _lowStockThreshold = 5;
  List<StockValuationLine> _rows = const [];
  List<NonTrackedMarginLine> _nonTracked = const [];
  String? _nonTrackedError;
  DateTime _snapshotDate = BusinessDate.today();

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    setState(() {
      _loading = !_hasLoaded;
      _error = null;
    });
    try {
      final client = Supabase.instance.client;
      final profile = await AdminProfileRepository(client).fetchProfile();
      final repository = InventoryRepository(client);
      final rows = await repository.fetchStockValuation();
      List<NonTrackedMarginLine> nonTracked = const [];
      String? nonTrackedError;
      try {
        nonTracked = await repository.fetchNonTrackedMargins();
      } catch (error) {
        nonTrackedError =
            'Non-tracked margin data is unavailable. Apply the costing migration.';
      }
      if (!mounted) return;
      setState(() {
        _lowStockThreshold = profile.lowStockThreshold;
        _rows = rows;
        _nonTracked = nonTracked;
        _nonTrackedError = nonTrackedError;
        _snapshotDate = BusinessDate.today();
        _hasLoaded = true;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  List<StockValuationLine> get _visibleRows => _lowStockOnly
      ? _rows.where((r) => r.stockQuantity <= _lowStockThreshold).toList()
      : _rows;

  InventoryValuationTotals get _totals =>
      inventoryValuationTotals(_visibleRows);

  List<List<String>> get _tableRows =>
      inventoryValuationTableRows(_visibleRows, _lowStockThreshold);

  List<String> get _totalRow => [
    'Total',
    '${_totals.quantity}',
    '',
    '',
    money(_totals.costCents),
    money(_totals.retailCents),
    _totals.expectedProfitCents == null
        ? 'N/A'
        : money(_totals.expectedProfitCents!),
    '',
    '',
  ];

  String get _subtitle =>
      '${_lowStockOnly ? 'Low / sold out tracked stock' : 'Current tracked stock'} snapshot as of ${BusinessDate.iso(_snapshotDate)}';

  String get _costNote =>
      'Known = exact cost from a linked GRN batch. Estimated = latest valid purchase cost '
      'for unlinked stock, then item default cost. Legacy valuation without source '
      'breakdown is conservatively shown as estimated. Cost value totals known + '
      'estimated units only; ${_totals.costUnknownQuantity} unit(s) have unknown cost. '
      'Potential stock profit is unavailable when any cost is unknown.';

  List<(String, String)> get _kpis => [
    ('Tracked Items', '${_visibleRows.length}'),
    (
      'Low / Sold Out',
      '${_visibleRows.where((r) => r.stockQuantity <= _lowStockThreshold).length}',
    ),
    ('Known GRN Cost', money(_totals.knownCostCents)),
    ('Estimated Cost', money(_totals.estimatedCostCents)),
    ('Cost Pending Units', '${_totals.costUnknownQuantity}'),
    ('Total Cost Value', money(_totals.costCents)),
    ('Total Retail Value', money(_totals.retailCents)),
    (
      _totals.estimatedQuantity > 0
          ? 'Estimated Stock Profit'
          : 'Potential Stock Profit',
      _totals.expectedProfitCents == null
          ? 'N/A'
          : money(_totals.expectedProfitCents!),
    ),
  ];

  ReportExtraTable get _nonTrackedTable => ReportExtraTable(
    title: 'Non-tracked goods · estimated unit margins',
    columns: const [
      'Item',
      'Selling Price',
      'Estimated Cost',
      'Unit Margin',
      'Cost Status',
    ],
    rows: [
      for (final line in _nonTracked)
        [
          line.itemName,
          money((line.sellingPrice * 100).round()),
          line.estimatedUnitCost == null
              ? 'Not tracked'
              : 'Rs. ${line.estimatedUnitCost!.toStringAsFixed(2)}',
          line.unitMargin == null
              ? 'N/A'
              : 'Rs. ${line.unitMargin!.toStringAsFixed(2)}',
          line.costState,
        ],
    ],
    note:
        _nonTrackedError ??
        'These menu items have no direct stock quantity. Estimated margins are separate from tracked stock valuation.',
  );

  Future<void> _exportPdf() async {
    final path = await exportReportPdf(
      filePrefix: 'inventory_valuation_report',
      title: 'Inventory & Stock Valuation Report',
      subtitle: _subtitle,
      kpis: _kpis,
      tableHeaders: _columns,
      tableRows: _tableRows,
      totalRow: _totalRow,
      tableNote: _costNote,
      extraTables: _lowStockOnly ? const [] : [_nonTrackedTable],
      chartTitle: 'Top Stock Value Items (Retail)',
      chartItems: inventoryStockValueChartItems(_visibleRows),
      pageFormat: PdfPageFormat.a4.landscape,
    );
    if (path == null) return;
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('PDF saved: $path')));
  }

  @override
  Widget build(BuildContext context) {
    final chartItems = inventoryStockValueChartItems(_visibleRows);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Inventory & Stock Valuation Report',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                ),
              ),
              FilledButton.icon(
                onPressed: _loading || _error != null ? null : _exportPdf,
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('Export PDF'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('All stock'),
                selected: !_lowStockOnly,
                onSelected: (_) => setState(() => _lowStockOnly = false),
              ),
              ChoiceChip(
                label: const Text('Low / sold out'),
                selected: _lowStockOnly,
                onSelected: (_) => setState(() => _lowStockOnly = true),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading && !_hasLoaded)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_error != null && !_hasLoaded)
            Text(_error!, style: const TextStyle(color: Colors.redAccent))
          else
            ReportPaperPreview(
              reportTitle: 'Inventory & Stock Valuation Report',
              subtitle: _subtitle,
              kpis: _kpis,
              columns: _columns,
              rows: _tableRows,
              totalRow: _totalRow,
              tableNote: _costNote,
              extraTables: _lowStockOnly ? const [] : [_nonTrackedTable],
              chartTitle: 'Top Stock Value Items (Retail)',
              chartItems: chartItems,
            ),
        ],
      ),
    );
  }
}
