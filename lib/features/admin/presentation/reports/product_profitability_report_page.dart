import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../accounts/data/accounts_repository.dart';
import '../../../accounts/data/business_report.dart';
import '../../../accounts/presentation/business_date_controls.dart';
import 'report_widgets.dart';

class ProductProfitabilityReportPage extends StatefulWidget {
  const ProductProfitabilityReportPage({super.key});

  @override
  State<ProductProfitabilityReportPage> createState() =>
      ProductProfitabilityReportPageState();
}

class ProductProfitabilityReportPageState
    extends State<ProductProfitabilityReportPage> {
  late final AccountsRepository _repository = AccountsRepository(
    Supabase.instance.client,
  );
  ReportPeriod _period = ReportPeriod.day;
  late ReportRange _range = ReportRange.forPeriod(
    ReportPeriod.day,
    BusinessDate.today(),
  );
  String _group = 'item';
  List<ProductProfitabilityRow> _rows = const [];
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
    setState(() {
      _loading = !_hasLoaded;
      _error = null;
    });
    try {
      final rows = await _repository.fetchProductProfitability(
        _range,
        group: _group,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _rows = rows;
        _hasLoaded = true;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = accountsError(error);
        _loading = false;
      });
    }
  }

  int get _quantity => _rows.fold(0, (sum, row) => sum + row.quantitySold);
  int get _gross => _rows.fold(0, (sum, row) => sum + row.grossSalesCents);
  int get _discount => _rows.fold(0, (sum, row) => sum + row.discountCents);
  int get _net => _rows.fold(0, (sum, row) => sum + row.netSalesCents);
  int get _cost => _rows.fold(0, (sum, row) => sum + row.knownCostCents);
  int get _unknown => _rows.fold(0, (sum, row) => sum + row.unknownLines);
  int? get _profit => _unknown == 0 ? _net - _cost : null;

  List<List<String>> get _tableRows => [
    for (final row in _rows)
      [
        row.label,
        '${row.quantitySold}',
        money(row.grossSalesCents),
        money(row.discountCents),
        money(row.netSalesCents),
        money(row.knownCostCents),
        '${row.unknownLines}',
        row.grossProfitCents == null ? 'N/A' : money(row.grossProfitCents!),
      ],
  ];

  List<String> get _totalRow => [
    'Total',
    '$_quantity',
    money(_gross),
    money(_discount),
    money(_net),
    money(_cost),
    '$_unknown',
    _profit == null ? 'N/A' : money(_profit!),
  ];

  List<(String, String)> get _kpis => [
    ('Quantity sold', '$_quantity'),
    ('Gross sales', money(_gross)),
    ('Discounts', money(_discount)),
    ('Net sales', money(_net)),
    ('Known item cost', money(_cost)),
    ('Gross profit', _profit == null ? 'N/A' : money(_profit!)),
  ];

  String get _title => _group == 'item'
      ? 'Product Profitability Report'
      : 'Category Profitability Report';

  String get _note =>
      'Bill discounts are allocated proportionally across sold items. Gross profit is shown only when every line has a saved sale-time cost and no uncosted modifiers. Category names use each item’s current category.';

  Future<void> _exportPdf() async {
    final path = await exportReportPdf(
      filePrefix: _group == 'item'
          ? 'product_profitability_report'
          : 'category_profitability_report',
      title: _title,
      subtitle:
          'Period: ${BusinessDate.iso(_range.start)} to ${BusinessDate.iso(_range.end)}',
      kpis: _kpis,
      tableHeaders: const [
        'Product / Category',
        'Qty',
        'Gross sales',
        'Discount',
        'Net sales',
        'Known cost',
        'Unknown lines',
        'Gross profit',
      ],
      tableRows: _tableRows,
      totalRow: _rows.isEmpty ? null : _totalRow,
      tableNote: _note,
      pageFormat: PdfPageFormat.a4.landscape,
    );
    if (path == null || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('PDF saved: $path')));
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _title,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: _loading || _error != null || _rows.isEmpty
                  ? null
                  : _exportPdf,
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
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'item', label: Text('By product')),
              ButtonSegment(value: 'category', label: Text('By category')),
            ],
            selected: {_group},
            onSelectionChanged: (selection) {
              setState(() => _group = selection.first);
              refresh();
            },
          ),
        ),
        const SizedBox(height: 18),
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
            reportTitle: _title,
            subtitle:
                'Period: ${BusinessDate.iso(_range.start)} to ${BusinessDate.iso(_range.end)}',
            kpis: _kpis,
            columns: const [
              'Product / Category',
              'Qty',
              'Gross sales',
              'Discount',
              'Net sales',
              'Known cost',
              'Unknown lines',
              'Gross profit',
            ],
            rows: _tableRows,
            totalRow: _rows.isEmpty ? null : _totalRow,
            tableNote: _note,
          ),
      ],
    ),
  );
}
