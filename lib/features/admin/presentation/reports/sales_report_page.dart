import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../accounts/data/accounts_repository.dart';
import '../../../accounts/data/business_report.dart';
import '../../../accounts/presentation/business_date_controls.dart';
import '../business_trend_chart.dart';
import 'report_widgets.dart';

class SalesReportPage extends StatefulWidget {
  const SalesReportPage({super.key, this.repository});
  final AccountsRepository? repository;

  @override
  State<SalesReportPage> createState() => SalesReportPageState();
}

class SalesReportPageState extends State<SalesReportPage> {
  late final AccountsRepository _repo =
      widget.repository ?? AccountsRepository(Supabase.instance.client);

  ReportPeriod _period = ReportPeriod.day;
  late ReportRange _range = ReportRange.forPeriod(
    ReportPeriod.day,
    BusinessDate.today(),
  );
  bool _loading = true;
  final bool _pdfPreview = true;
  String? _error;
  BusinessReport? _report;
  List<ProductSales> _topProducts = const [];
  RealizedProfitSummary? _realizedProfit;
  String? _profitError;

  List<List<String>> get _itemRows => [
    for (final p in _topProducts)
      [p.name, '${p.quantity}', money(p.amountCents)],
  ];

  List<String> get _itemTotal => [
    'Shown items total',
    '${_topProducts.fold<int>(0, (sum, p) => sum + p.quantity)}',
    money(_topProducts.fold<int>(0, (sum, p) => sum + p.amountCents)),
  ];

  List<(String, String)> _summary(BusinessReport report) => [
    ('Gross sales before discounts', money(report.grossSalesBeforeDiscount)),
    ('Discounts deducted', '-${money(report.discount)}'),
    ('Net sales after discounts', money(report.sales)),
    ('Completed orders', '${report.orderCount}'),
    ('Avg net order value', money(report.averageBill)),
    if (_realizedProfit != null) ...[
      ('Known sale cost', money(_realizedProfit!.knownCostCents)),
      (
        _realizedProfit!.unknownLines == 0
            ? 'Gross margin from saved costs'
            : 'Gross margin (cost missing on ${_realizedProfit!.unknownLines} line(s))',
        _realizedProfit!.profitCents == null
            ? 'N/A'
            : money(_realizedProfit!.profitCents!),
      ),
    ],
  ];

  String? get _costNote =>
      _profitError ??
      (_realizedProfit?.unknownLines == 0
          ? 'Gross margin uses sale-time item costs; default and recipe costs are estimates. Modifier costs and operating expenses are not included.'
          : _realizedProfit == null
          ? null
          : 'Realized gross profit is unavailable until all sale lines have a known cost. Historical lines are not guessed from current prices.');

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      RealizedProfitSummary? realizedProfit;
      String? profitError;
      final results = await Future.wait<Object>([
        _repo.fetch(_range),
        _repo.fetchTopProducts(_range),
      ]);
      try {
        realizedProfit = await _repo.fetchRealizedProfit(_range);
      } catch (_) {
        profitError =
            'Sale cost snapshots are unavailable. Apply the costing migration.';
      }
      if (!mounted) return;
      setState(() {
        _report = results[0] as BusinessReport;
        _topProducts = results[1] as List<ProductSales>;
        _realizedProfit = realizedProfit;
        _profitError = profitError;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = accountsError(e);
        _loading = false;
      });
    }
  }

  Future<void> _exportPdf() async {
    final report = _report;
    if (report == null) return;
    final path = await exportReportPdf(
      filePrefix: 'sales_report',
      title: 'Sales & Revenue Report',
      subtitle:
          'Period: ${BusinessDate.iso(_range.start)} to ${BusinessDate.iso(_range.end)}',
      kpis: _summary(report),
      tableHeaders: const [
        'Item (top 8)',
        'Qty Sold',
        'Line subtotal before bill discounts',
      ],
      tableRows: _itemRows,
      totalRow: _topProducts.isEmpty ? null : _itemTotal,
      tableNote: _costNote,
      chartTitle: 'Sales by Payment Method',
      chartItems: _paymentChartItems(report),
    );
    if (path == null) return;
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('PDF saved: $path')));
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final avgOrder = report == null || report.orderCount == 0
        ? 0
        : (report.sales / report.orderCount).round();
    final maxPayment = report == null || report.payments.isEmpty
        ? 1
        : report.payments
              .map((e) => e.amountCents)
              .reduce((a, b) => a > b ? a : b);
    final maxOrderType = report == null || report.orderTypes.isEmpty
        ? 1
        : report.orderTypes
              .map((e) => e.amountCents)
              .reduce((a, b) => a > b ? a : b);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Sales & Revenue Report',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                ),
              ),
              FilledButton.icon(
                onPressed: report == null ? null : _exportPdf,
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
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.redAccent))
          else if (report != null && _pdfPreview)
            ReportPaperPreview(
              reportTitle: 'Sales & Revenue Report',
              subtitle:
                  'Period: ${BusinessDate.iso(_range.start)} to ${BusinessDate.iso(_range.end)}',
              kpis: _summary(report),
              columns: const [
                'Item (top 8)',
                'Qty Sold',
                'Line subtotal before bill discounts',
              ],
              rows: _itemRows,
              totalRow: _topProducts.isEmpty ? null : _itemTotal,
              tableNote: _costNote,
              chartTitle: 'Sales by Payment Method',
              chartItems: _paymentChartItems(report),
            )
          else if (report != null) ...[
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                ReportKpiCard(
                  label: 'Net Sales',
                  value: money(report.sales),
                  icon: Icons.payments_outlined,
                ),
                ReportKpiCard(
                  label: 'Completed Orders',
                  value: '${report.orderCount}',
                  icon: Icons.receipt_long_outlined,
                  color: Colors.lightBlueAccent,
                ),
                ReportKpiCard(
                  label: 'Total Discounts',
                  value: money(report.discount),
                  icon: Icons.discount_outlined,
                  color: Colors.orangeAccent,
                ),
                ReportKpiCard(
                  label: 'Avg Order Value',
                  value: money(avgOrder),
                  icon: Icons.analytics_outlined,
                ),
              ],
            ),
            const SizedBox(height: 18),
            ReportChartVisibility(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: PosPalette.of(context).panel,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: PosPalette.of(context).border),
                    ),
                    child: BusinessTrendChart(
                      points: report.trend,
                      hourly: _range.bucket == 'hour',
                      monthly: _range.bucket == 'month',
                    ),
                  ),
                  const SizedBox(height: 18),
                  LayoutBuilder(
                    builder: (context, box) {
                      final paymentChart = ReportBarChartCard(
                        title: 'Sales by Payment Method',
                        subtitle:
                            'Breakdown of completed orders by payment type',
                        items: [
                          for (final row in report.payments)
                            ReportBarItem(
                              label:
                                  '${row.label.toUpperCase()} (${row.count})',
                              valueLabel: money(row.amountCents),
                              fraction: maxPayment == 0
                                  ? 0
                                  : row.amountCents / maxPayment,
                            ),
                        ],
                      );
                      final serviceChart = ReportBarChartCard(
                        title: 'Sales by Service Type',
                        subtitle: 'Takeaway, Dining, and Party breakdown',
                        items: [
                          for (final row in report.orderTypes)
                            ReportBarItem(
                              label:
                                  '${row.label.toUpperCase()} (${row.count})',
                              valueLabel: money(row.amountCents),
                              fraction: maxOrderType == 0
                                  ? 0
                                  : row.amountCents / maxOrderType,
                              color: Colors.lightBlueAccent,
                            ),
                        ],
                      );
                      if (box.maxWidth >= 800) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: paymentChart),
                            const SizedBox(width: 16),
                            Expanded(child: serviceChart),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          paymentChart,
                          const SizedBox(height: 16),
                          serviceChart,
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                ],
              ),
            ),
            ReportTableCard(
              title: 'Top Selling Items',
              columns: const ['Item', 'Qty Sold', 'Revenue'],
              rows: [
                for (final p in _topProducts)
                  [p.name, '${p.quantity}', money(p.amountCents)],
              ],
            ),
          ],
        ],
      ),
    );
  }

  List<ReportBarItem> _paymentChartItems(BusinessReport report) {
    final maximum = report.payments.isEmpty
        ? 1
        : report.payments
              .map((e) => e.amountCents)
              .reduce((a, b) => a > b ? a : b);
    return [
      for (final payment in report.payments)
        ReportBarItem(
          label: '${payment.label.toUpperCase()} (${payment.count})',
          valueLabel: money(payment.amountCents),
          fraction: payment.amountCents / maximum,
        ),
    ];
  }
}
