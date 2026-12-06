import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../accounts/data/business_report.dart';
import '../../../accounts/presentation/business_date_controls.dart';
import 'cash_drawer_report_data.dart';
import 'report_widgets.dart';

class CashDrawerReportPage extends StatefulWidget {
  const CashDrawerReportPage({super.key, this.cashierComparison = false});
  final bool cashierComparison;
  @override
  State<CashDrawerReportPage> createState() => CashDrawerReportPageState();
}

class CashDrawerReportPageState extends State<CashDrawerReportPage> {
  ReportPeriod _period = ReportPeriod.day;
  late ReportRange _range = ReportRange.forPeriod(
    ReportPeriod.day,
    BusinessDate.today(),
  );
  bool _loading = true;
  bool _hasLoaded = false;
  String? _error;
  List<ShiftReportRow> _shifts = const [];
  List<CashierSalesReportRow> _cashierSales = const [];
  Map<String, String> _cashierSalesNames = const {};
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
      final start = '${BusinessDate.iso(_range.start)}T00:00:00+05:30';
      final end =
          '${BusinessDate.iso(_range.end.add(const Duration(days: 1)))}T00:00:00+05:30';
      final client = Supabase.instance.client;
      final rows = <Map<String, dynamic>>[];
      for (var offset = 0; ; offset += 500) {
        final page = await client
            .from('cashier_shifts')
            .select()
            .gte('opened_at', start)
            .lt('opened_at', end)
            .order('opened_at', ascending: false)
            .order('id', ascending: false)
            .range(offset, offset + 499);
        rows.addAll(page.map((value) => Map<String, dynamic>.from(value)));
        if (page.length < 500) break;
      }
      List<CashierSalesReportRow> cashierSales = const [];
      if (widget.cashierComparison) {
        final result = await client.rpc(
          'get_cashier_sales_report',
          params: {
            'p_start': BusinessDate.iso(_range.start),
            'p_end': BusinessDate.iso(_range.end),
          },
        );
        cashierSales = (result as List)
            .map(
              (row) => CashierSalesReportRow.fromJson(
                Map<String, dynamic>.from(row as Map),
              ),
            )
            .toList(growable: false);
      }
      final cashierIds = {
        ...rows
            .map((row) => row['opened_by']?.toString())
            .whereType<String>()
            .where((id) => id.isNotEmpty),
        ...cashierSales.map((row) => row.cashierId).whereType<String>(),
      }.toList(growable: false);
      Map<String, String> cashierNames = const {};
      if (cashierIds.isNotEmpty) {
        try {
          final names = await client.rpc(
            'get_cashier_shift_names',
            params: {'p_user_ids': cashierIds},
          );
          if (names is List) cashierNames = cashierNamesFromRows(names);
        } catch (_) {
          // Existing reports still show recorded IDs before the name RPC is applied.
        }
      }
      final shifts = <ShiftReportRow>[];
      for (final raw in rows) {
        final row = Map<String, dynamic>.from(raw);
        Map<String, dynamic>? breakdown;
        try {
          final asOf =
              row['closed_at'] ?? DateTime.now().toUtc().toIso8601String();
          final value = await client.rpc(
            '_cashier_shift_totals',
            params: {'p_shift_id': row['id'], 'p_as_of': asOf},
          );
          if (value is Map) breakdown = Map<String, dynamic>.from(value);
        } catch (_) {
          // Close snapshots still render if the breakdown RPC is unavailable.
        }
        shifts.add(
          ShiftReportRow(
            row,
            breakdown,
            cashierNames[row['opened_by']?.toString()],
          ),
        );
      }
      if (!mounted || request != _request) return;
      setState(() {
        _shifts = shifts;
        _cashierSales = cashierSales;
        _cashierSalesNames = cashierNames;
        _hasLoaded = true;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = '$error';
        _loading = false;
      });
    }
  }

  String _date(DateTime? date, {String missing = '-'}) {
    if (date == null) return missing;
    final d = date.toLocal();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  String _variance(ShiftReportRow row) {
    if (!row.counted) return 'Not counted';
    final value = row.variance!;
    return value > 0
        ? 'Over ${money(value)}'
        : value < 0
        ? 'Short ${money(-value)}'
        : 'Balanced';
  }

  static const _shiftColumns = [
    'Cashier',
    'Status',
    'Opened',
    'Closed',
    'Opening Float',
    'Expected Cash',
    'Counted Cash',
    'Over / Short',
  ];
  static const _cashierColumns = [
    'Cashier',
    'Orders',
    'Gross sales',
    'Discounts',
    'Net sales',
    'Cash',
    'Card',
    'Transfer',
    'Lanka QR',
    'Other',
  ];

  String _cashierName(CashierSalesReportRow row) {
    final id = row.cashierId;
    if (id == null || id.isEmpty) return 'Unassigned';
    final name = _cashierSalesNames[id]?.trim();
    if (name != null && name.isNotEmpty) return name;
    return id.length <= 8 ? 'ID: $id' : 'ID: ${id.substring(0, 8)}';
  }

  List<CashierSalesReportRow> get _cashierRows =>
      _cashierSales.toList()
        ..sort((a, b) => b.netSalesCents.compareTo(a.netSalesCents));

  List<String> _cashierValues(CashierSalesReportRow row) => [
    _cashierName(row),
    '${row.orderCount}',
    money(row.grossSalesCents),
    money(row.discountCents),
    money(row.netSalesCents),
    money(row.cashCents),
    money(row.cardCents),
    money(row.transferCents),
    money(row.lankaQrCents),
    money(row.otherCents),
  ];

  List<String> get _columns =>
      widget.cashierComparison ? _cashierColumns : _shiftColumns;

  List<List<String>> get _rows => widget.cashierComparison
      ? [for (final entry in _cashierRows) _cashierValues(entry)]
      : [
          for (final row in _shifts)
            [
              row.cashier,
              row.status,
              _date(row.openedAt),
              _date(row.closedAt, missing: 'In progress'),
              money(row.opening),
              money(row.expected),
              row.actual == null ? 'Not counted' : money(row.actual!),
              _variance(row),
            ],
        ];
  List<String> _totalRow(ShiftReportSummary summary) => [
    'Total (${summary.totalShifts} shifts)',
    '',
    '',
    '',
    money(_shifts.fold(0, (sum, row) => sum + row.opening)),
    money(summary.expectedAll),
    money(summary.actualCounted),
    summary.varianceCounted < 0
        ? 'Short ${money(-summary.varianceCounted)}'
        : summary.varianceCounted > 0
        ? 'Over ${money(summary.varianceCounted)}'
        : 'Balanced',
  ];
  List<String> _cashierTotalRow() {
    int total(int Function(CashierSalesReportRow) select) =>
        _cashierSales.fold(0, (sum, row) => sum + select(row));
    return [
      'All cashiers',
      '${total((row) => row.orderCount)}',
      money(total((row) => row.grossSalesCents)),
      money(total((row) => row.discountCents)),
      money(total((row) => row.netSalesCents)),
      money(total((row) => row.cashCents)),
      money(total((row) => row.cardCents)),
      money(total((row) => row.transferCents)),
      money(total((row) => row.lankaQrCents)),
      money(total((row) => row.otherCents)),
    ];
  }

  List<ReportExtraTable> get _detailTables => [
    ReportExtraTable(
      title: 'Cash reconciliation by shift',
      columns: const [
        'Opened',
        'Cash sales',
        'Paid in',
        'Supplier out',
        'Cash expenses',
        'Drawer out',
        'Calculated',
        'Snapshot difference',
      ],
      rows: [
        for (final row in _shifts)
          [
            _date(row.openedAt),
            row.hasBreakdown ? money(row.cashSales) : 'Unavailable',
            row.hasBreakdown ? money(row.paidIn) : 'Unavailable',
            row.hasBreakdown ? money(row.supplierOut) : 'Unavailable',
            row.hasBreakdown ? money(row.expenseOut) : 'Unavailable',
            row.hasBreakdown ? money(row.paidOut) : 'Unavailable',
            row.calculatedExpected == null
                ? 'Unavailable'
                : money(row.calculatedExpected!),
            row.calculatedExpected == null || row.closedAt == null
                ? '-'
                : money(row.expected - row.calculatedExpected!),
          ],
      ],
    ),
  ];
  String get _subtitle =>
      'Opened: ${BusinessDate.iso(_range.start)} to '
      '${BusinessDate.iso(_range.end)} · Asia/Colombo';
  String get _note =>
      'Expected = opening float + cash sales + paid in - supplier cash payments '
      '- cash expenses - drawer paid out. Counted cash and over/short include only shifts '
      'closed with an actual count; open and auto-closed uncounted shifts are excluded. '
      'A negative expected balance means recorded cash out exceeds available cash. '
      'Cash refunds/drops must be recorded as drawer paid out to appear here. '
      'Cashier shows the recorded auth display name when available, otherwise '
      'an abbreviated ID. Unassigned means no identity was saved.';
  String get _cashierNote =>
      'Sales are attributed to the authenticated staff account that created each order. '
      'Orders created before cashier attribution was enabled appear as Unassigned. '
      'Payment totals include recorded split payments where available.';
  List<(String, String)> _kpis(ShiftReportSummary summary) {
    if (widget.cashierComparison) {
      final orders = _cashierSales.fold(0, (sum, row) => sum + row.orderCount);
      return [
        ('Cashiers', '${_cashierSales.length}'),
        ('Completed orders', '$orders'),
        (
          'Gross sales',
          money(_cashierSales.fold(0, (sum, row) => sum + row.grossSalesCents)),
        ),
        (
          'Discounts',
          money(_cashierSales.fold(0, (sum, row) => sum + row.discountCents)),
        ),
        (
          'Net sales',
          money(_cashierSales.fold(0, (sum, row) => sum + row.netSalesCents)),
        ),
      ];
    }
    return [
      (
        'Total shifts',
        '${summary.totalShifts} (${summary.openShifts} open, ${summary.uncountedShifts} uncounted)',
      ),
      ('Expected cash · all', money(summary.expectedAll)),
      ('Expected · counted', money(summary.expectedCounted)),
      ('Actual · counted', money(summary.actualCounted)),
      (
        'Net over / short · counted',
        summary.varianceCounted < 0
            ? 'Short ${money(-summary.varianceCounted)}'
            : summary.varianceCounted > 0
            ? 'Over ${money(summary.varianceCounted)}'
            : 'Balanced',
      ),
    ];
  }

  Future<void> _exportPdf() async {
    final summary = ShiftReportSummary(_shifts);
    final path = await exportReportPdf(
      filePrefix: widget.cashierComparison
          ? 'cashier_sales_comparison'
          : 'cash_drawer_report',
      title: widget.cashierComparison
          ? 'Cashier Sales Comparison Report'
          : 'Cashier Shifts & Drawer Report',
      subtitle: _subtitle,
      kpis: _kpis(summary),
      tableHeaders: _columns,
      tableRows: _rows,
      totalRow: widget.cashierComparison
          ? (_cashierSales.isEmpty ? null : _cashierTotalRow())
          : _totalRow(summary),
      tableNote: widget.cashierComparison ? _cashierNote : _note,
      extraTables: widget.cashierComparison ? const [] : _detailTables,
      pageFormat: PdfPageFormat.a4.landscape,
    );
    if (path == null || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('PDF saved: $path')));
  }

  @override
  Widget build(BuildContext context) {
    final summary = ShiftReportSummary(_shifts);
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.cashierComparison
                      ? 'Cashier Sales Comparison'
                      : 'Cashier Shifts & Drawer Report',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                ),
              ),
              FilledButton.icon(
                onPressed:
                    _loading ||
                        _error != null ||
                        (widget.cashierComparison
                            ? _cashierSales.isEmpty
                            : _shifts.isEmpty)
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
              reportTitle: widget.cashierComparison
                  ? 'Cashier Sales Comparison Report'
                  : 'Cashier Shifts & Drawer Report',
              subtitle: _subtitle,
              kpis: _kpis(summary),
              columns: _columns,
              rows: _rows,
              totalRow: widget.cashierComparison
                  ? (_cashierSales.isEmpty ? null : _cashierTotalRow())
                  : _totalRow(summary),
              tableNote: widget.cashierComparison ? _cashierNote : _note,
              extraTables: widget.cashierComparison ? const [] : _detailTables,
            ),
        ],
      ),
    );
  }
}
