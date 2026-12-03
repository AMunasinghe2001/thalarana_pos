import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../data/business_report.dart';

class ReportDashboard extends StatelessWidget {
  const ReportDashboard({
    super.key,
    required this.report,
    required this.monthly,
    this.onVoid,
  });
  final BusinessReport report;
  final bool monthly;
  final ValueChanged<FinanceEntry>? onVoid;
  Widget _panel(Widget child) => Builder(
    builder: (context) => Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: PosPalette.of(context).panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PosPalette.of(context).border),
      ),
      child: child,
    ),
  );
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LayoutBuilder(
        builder: (context, box) {
          final columns = box.maxWidth >= 1100
              ? 5
              : box.maxWidth >= 680
              ? 3
              : box.maxWidth >= 420
              ? 2
              : 1;
          final width = (box.maxWidth - (columns - 1) * 12) / columns;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _stat(
                width,
                'Net sales',
                report.sales,
                Icons.point_of_sale,
                AppTheme.posGreen,
              ),
              _stat(
                width,
                'Other income',
                report.income,
                Icons.add_circle_outline,
                Colors.lightBlueAccent,
              ),
              _stat(
                width,
                'Total income',
                report.sales + report.income,
                Icons.account_balance_wallet_outlined,
                AppTheme.posGreen,
              ),
              _stat(
                width,
                'Expenses',
                report.expense,
                Icons.remove_circle_outline,
                Colors.orangeAccent,
              ),
              _stat(
                width,
                'Net balance',
                report.net,
                Icons.balance_rounded,
                report.net < 0 ? Colors.redAccent : AppTheme.posGreen,
              ),
            ],
          );
        },
      ),
      const SizedBox(height: 12),
      Text(
        '${report.orderCount} completed orders   •   Discounts ${money(report.discount)}   •   Average bill ${money(report.averageBill)}',
        style: const TextStyle(color: Color(0xFF99A69B), fontSize: 12),
      ),
      const SizedBox(height: 8),
      const Text(
        'Net balance = discounted completed sales + other income − recorded expenses. This is not stock-cost profit. All totals use the selected period.',
        style: TextStyle(fontSize: 11, color: Color(0xFF99A69B)),
      ),
      const SizedBox(height: 20),
      _panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              monthly ? 'Monthly movement' : 'Daily movement',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Green: sales + other income     Orange: expenses',
              style: TextStyle(fontSize: 11, color: Color(0xFF99A69B)),
            ),
            const SizedBox(height: 12),
            if (report.trend.isEmpty)
              const Text('No activity for this period.')
            else
              SizedBox(
                height: 215,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: report.trend.length,
                  separatorBuilder: (_, index) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final point = report.trend[index];
                    final maximum = report.trend.fold<int>(
                      1,
                      (max, item) => [
                        max,
                        item.sales + item.income,
                        item.expense,
                      ].reduce((a, b) => a > b ? a : b),
                    );
                    return SizedBox(
                      width: 112,
                      child: Column(
                        children: [
                          Expanded(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                _bar(
                                  point.sales + point.income,
                                  maximum,
                                  AppTheme.posGreen,
                                ),
                                const SizedBox(width: 6),
                                _bar(
                                  point.expense,
                                  maximum,
                                  Colors.orangeAccent,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            monthly
                                ? BusinessDate.iso(point.date).substring(0, 7)
                                : BusinessDate.iso(point.date).substring(5),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            '+ ${money(point.sales + point.income)}',
                            style: const TextStyle(
                              fontSize: 9,
                              color: AppTheme.posGreen,
                            ),
                          ),
                          Text(
                            '− ${money(point.expense)}',
                            style: const TextStyle(
                              fontSize: 9,
                              color: Colors.orangeAccent,
                            ),
                          ),
                          Text(
                            'Net ${money(point.net)}',
                            style: const TextStyle(fontSize: 9),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      LayoutBuilder(
        builder: (context, box) {
          final orderTypes = _breakdown(
            'Sales by order type',
            report.orderTypes,
          );
          final payments = _breakdown('Sales by payment', report.payments);
          return box.maxWidth >= 700
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: orderTypes),
                    const SizedBox(width: 16),
                    Expanded(child: payments),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [orderTypes, const SizedBox(height: 12), payments],
                );
        },
      ),
      const SizedBox(height: 20),
      _panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Income & expense history',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'Latest ${report.entries.length} of ${report.entryCount} entries in this period. Totals include all active entries.',
              style: const TextStyle(fontSize: 11, color: Color(0xFF99A69B)),
            ),
            const SizedBox(height: 12),
            if (report.entries.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text('No manual income or expenses recorded.'),
                ),
              ),
            ...report.entries.map(
              (entry) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      entry.voided
                          ? Icons.block
                          : entry.type == 'income'
                          ? Icons.add_circle_outline
                          : Icons.remove_circle_outline,
                      color: entry.voided
                          ? Colors.grey
                          : entry.type == 'income'
                          ? AppTheme.posGreen
                          : Colors.orangeAccent,
                      size: 21,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.category,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              decoration: entry.voided
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          Text(
                            '${BusinessDate.iso(entry.date)} · ${entry.type}${entry.voided ? ' · Voided' : ''}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF99A69B),
                            ),
                          ),
                          if (entry.note.isNotEmpty)
                            Text(
                              entry.note,
                              style: const TextStyle(fontSize: 12),
                            ),
                          Text(
                            money(entry.amountCents),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                    if (!entry.voided)
                      TextButton(
                        onPressed: onVoid == null ? null : () => onVoid!(entry),
                        child: const Text('Void'),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );
  Widget _stat(
    double width,
    String label,
    int cents,
    IconData icon,
    Color color,
  ) => SizedBox(
    width: width,
    child: _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(height: 12),
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: Color(0xFF99A69B)),
          ),
          const SizedBox(height: 7),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              money(cents),
              style: TextStyle(
                color: color,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    ),
  );
  Widget _bar(int value, int maximum, Color color) => Tooltip(
    message: money(value),
    child: Container(
      width: 24,
      height: value == 0 ? 2 : 112 * value / maximum,
      decoration: BoxDecoration(
        color: color.withValues(alpha: value == 0 ? .2 : .8),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
      ),
    ),
  );
  Widget _breakdown(String title, List<ReportBreakdown> rows) => _panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        if (rows.isEmpty) const Text('No completed sales.'),
        ...rows.map(
          (row) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${row.label} (${row.count})',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                Text(
                  money(row.amountCents),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
