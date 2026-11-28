import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../accounts/data/business_report.dart';
import 'business_trend_chart.dart';

class DashboardPanel extends StatelessWidget {
  const DashboardPanel({super.key, required this.child, this.color});
  final Widget child;
  final Color? color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: color ?? AppTheme.posPanel,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: Colors.white.withValues(alpha: .06)),
    ),
    child: child,
  );
}

class AdminDashboard extends StatelessWidget {
  const AdminDashboard({
    super.key,
    required this.report,
    this.monthly = false,
    this.hourly = false,
    this.topProducts = const [],
    this.topProductsError,
  });
  final BusinessReport report;
  final bool monthly, hourly;
  final List<ProductSales> topProducts;
  final String? topProductsError;
  static const orange = Color(0xFFEAA263);
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final columns = box.maxWidth >= 850
          ? 3
          : box.maxWidth >= 520
          ? 2
          : 1;
      final width = (box.maxWidth - (columns - 1) * 14) / columns;
      final stats = [
        (
          'Net sales',
          money(report.sales),
          Icons.payments_outlined,
          AppTheme.posGreen,
        ),
        (
          'Other income',
          money(report.income),
          Icons.add_circle_outline,
          Colors.lightBlueAccent,
        ),
        (
          'Total income',
          money(report.sales + report.income),
          Icons.account_balance_wallet_outlined,
          AppTheme.posGreen,
        ),
        (
          'Completed orders',
          '${report.orderCount}',
          Icons.receipt_long_outlined,
          Colors.lightBlueAccent,
        ),
        (
          'Expenses',
          money(report.expense),
          Icons.account_balance_wallet_outlined,
          orange,
        ),
        (
          'Net balance',
          money(report.net),
          Icons.balance_rounded,
          report.net < 0 ? Colors.redAccent : AppTheme.posGreen,
        ),
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DashboardPanel(
            child: BusinessTrendChart(
              points: report.trend,
              monthly: monthly,
              hourly: hourly,
            ),
          ),
          const SizedBox(height: 18),
          _topProducts(),
          const SizedBox(height: 18),
          _topExpenses(),
          const SizedBox(height: 18),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: stats
                .map(
                  (stat) => SizedBox(
                    width: width,
                    child: DashboardPanel(
                      color: stat.$1 == 'Net sales'
                          ? const Color(0xFFFFF3E4)
                          : null,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            stat.$3,
                            color: stat.$1 == 'Net sales'
                                ? const Color(0xFFE87736)
                                : stat.$4,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            stat.$1,
                            style: TextStyle(
                              fontSize: 12,
                              color: stat.$1 == 'Net sales'
                                  ? const Color(0xFF637268)
                                  : const Color(0xFF99A69B),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                stat.$2,
                                style: TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.w800,
                                  color: stat.$1 == 'Net sales'
                                      ? const Color(0xFF26362E)
                                      : stat.$4,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 18),
          if (box.maxWidth >= 780)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _payments()),
                  const SizedBox(width: 18),
                  Expanded(child: _orders()),
                ],
              ),
            )
          else ...[
            _payments(),
            const SizedBox(height: 18),
            _orders(),
          ],
          const SizedBox(height: 18),
          DashboardPanel(
            child: Wrap(
              spacing: 32,
              runSpacing: 16,
              children: [
                _detail('Discounts', money(report.discount)),
                _detail('Average bill', money(report.averageBill)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Net balance = completed net sales + other income − recorded expenses. This is not stock-cost profit.',
            style: TextStyle(
              color: Color(0xFF99A69B),
              fontSize: 11,
              height: 1.5,
            ),
          ),
        ],
      );
    },
  );

  Widget _topProducts() => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Best-selling items',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 5),
        const Text(
          'Ranked by quantity sold in the selected period',
          style: TextStyle(color: Color(0xFF99A69B), fontSize: 11),
        ),
        const SizedBox(height: 18),
        if (topProducts.isEmpty)
          Text(
            topProductsError == null
                ? 'No completed item sales in this period.'
                : 'Top items are unavailable. Apply supabase/top_selling_products.sql and check order history read access.',
            style: const TextStyle(color: Color(0xFF99A69B), fontSize: 12),
          )
        else
          for (var i = 0; i < topProducts.length; i++)
            _ProductSalesRow(
              rank: i + 1,
              product: topProducts[i],
              maximum: topProducts.first.quantity,
            ),
      ],
    ),
  );
  Widget _detail(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        label,
        style: const TextStyle(color: Color(0xFF99A69B), fontSize: 12),
      ),
      const SizedBox(height: 6),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
    ],
  );

  Widget _topExpenses() => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Highest expenses',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 5),
        const Text(
          'Expense categories ranked by total spent in the selected period',
          style: TextStyle(color: Color(0xFF99A69B), fontSize: 11),
        ),
        const SizedBox(height: 18),
        if (report.expenses.isEmpty)
          const Text(
            'No recorded expenses in this period.',
            style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
          )
        else
          for (var i = 0; i < report.expenses.length; i++)
            _ExpenseRankRow(
              rank: i + 1,
              expense: report.expenses[i],
              total: report.expense,
            ),
      ],
    ),
  );

  Widget _payments() => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Payment mix',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 22),
        SizedBox(
          height: 144,
          child: Center(
            child: SizedBox.square(
              dimension: 144,
              child: CustomPaint(
                painter: _PaymentPainter(report.payments),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 100,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${report.orderCount}',
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const Text(
                        'orders',
                        style: TextStyle(
                          color: Color(0xFF99A69B),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        if (report.payments.isEmpty)
          const Text('No completed sales.')
        else
          for (var i = 0; i < report.payments.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Icon(
                    Icons.circle,
                    size: 9,
                    color: _PaymentPainter
                        .colors[i % _PaymentPainter.colors.length],
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _label(report.payments[i].label),
                          style: const TextStyle(fontSize: 12),
                        ),
                        Text(
                          '${report.payments[i].count} orders',
                          style: const TextStyle(
                            fontSize: 10,
                            color: Color(0xFF99A69B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: Text(
                      money(report.payments[i].amountCents),
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
      ],
    ),
  );
  Widget _orders() => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Orders by service',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        const Text(
          'Completed orders in the selected period',
          style: TextStyle(color: Color(0xFF99A69B), fontSize: 11),
        ),
        const SizedBox(height: 18),
        if (report.orderTypes.isEmpty)
          const Text('No completed orders.')
        else
          for (final row in report.orderTypes)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _label(row.label),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text(
                        '${row.count} orders',
                        style: const TextStyle(
                          color: Color(0xFF99A69B),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: report.orderCount == 0
                        ? 0
                        : (row.count / report.orderCount).clamp(0, 1),
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(6),
                    backgroundColor: Colors.white.withValues(alpha: .06),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    money(row.amountCents),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.posGreen,
                    ),
                  ),
                ],
              ),
            ),
      ],
    ),
  );
  String _label(String key) => switch (key) {
    'cash' => 'Cash',
    'card' => 'Card',
    'transfer' => 'Bank transfer',
    'takeaway' => 'Takeaway',
    'dining' => 'Dining',
    'party' => 'Party',
    _ => 'Other',
  };
}

class _ExpenseRankRow extends StatelessWidget {
  const _ExpenseRankRow({
    required this.rank,
    required this.expense,
    required this.total,
  });

  final int rank, total;
  final ReportBreakdown expense;

  @override
  Widget build(BuildContext context) {
    final share = total <= 0
        ? 0.0
        : (expense.amountCents / total).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Text(
              rank.toString().padLeft(2, '0'),
              style: TextStyle(
                color: rank == 1
                    ? AdminDashboard.orange
                    : const Color(0xFF99A69B),
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        expense.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${expense.count} ${expense.count == 1 ? 'entry' : 'entries'} · ${(share * 100).toStringAsFixed(1)}%',
                      style: const TextStyle(
                        color: Color(0xFF99A69B),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                LinearProgressIndicator(
                  value: share,
                  minHeight: 7,
                  borderRadius: BorderRadius.circular(8),
                  backgroundColor: Colors.white.withValues(alpha: .06),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    rank == 1 ? AdminDashboard.orange : const Color(0xFFD7864C),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          SizedBox(
            width: 112,
            child: Text(
              money(expense.amountCents),
              textAlign: TextAlign.end,
              style: const TextStyle(
                color: AdminDashboard.orange,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductSalesRow extends StatelessWidget {
  const _ProductSalesRow({
    required this.rank,
    required this.product,
    required this.maximum,
  });
  final int rank, maximum;
  final ProductSales product;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        SizedBox(
          width: 28,
          child: Text(
            rank.toString().padLeft(2, '0'),
            style: TextStyle(
              color: rank == 1
                  ? AdminDashboard.orange
                  : const Color(0xFF99A69B),
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Expanded(
          flex: 5,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${product.quantity} sold',
                    style: const TextStyle(
                      color: Color(0xFF99A69B),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              LinearProgressIndicator(
                value: maximum <= 0
                    ? 0
                    : (product.quantity / maximum).clamp(0, 1),
                minHeight: 7,
                borderRadius: BorderRadius.circular(8),
                backgroundColor: Colors.white.withValues(alpha: .06),
                valueColor: AlwaysStoppedAnimation<Color>(
                  rank == 1 ? AdminDashboard.orange : AppTheme.posGreen,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 18),
        SizedBox(
          width: 112,
          child: Text(
            money(product.amountCents),
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
          ),
        ),
      ],
    ),
  );
}

class _PaymentPainter extends CustomPainter {
  _PaymentPainter(this.rows);
  final List<ReportBreakdown> rows;
  static const colors = [
    AppTheme.posGreen,
    AdminDashboard.orange,
    Colors.lightBlueAccent,
    Colors.purpleAccent,
  ];
  @override
  void paint(Canvas canvas, Size size) {
    final ring = (Offset.zero & size).deflate(9);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12;
    canvas.drawArc(
      ring,
      0,
      math.pi * 2,
      false,
      paint..color = Colors.white.withValues(alpha: .06),
    );
    final total = rows.fold<int>(
      0,
      (sum, row) => sum + math.max(0, row.amountCents),
    );
    if (total == 0) return;
    var angle = -math.pi / 2;
    for (var i = 0; i < rows.length; i++) {
      final sweep = math.max(0, rows[i].amountCents) / total * math.pi * 2;
      canvas.drawArc(
        ring,
        angle,
        sweep,
        false,
        paint..color = colors[i % colors.length],
      );
      angle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _PaymentPainter old) => old.rows != rows;
}
