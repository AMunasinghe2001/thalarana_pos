import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../data/business_report.dart';
import '../data/daily_summary_repository.dart';

class DailySummaryDashboard extends StatelessWidget {
  const DailySummaryDashboard({super.key, required this.summary});
  final DailySalesSummary summary;
  Widget _panel(Widget child) => Builder(
    builder: (context) => Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: PosPalette.of(context).panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PosPalette.of(context).border),
      ),
      child: child,
    ),
  );
  String _label(String key) => switch (key) {
    'cash' => 'Cash sales',
    'card' => 'Card sales',
    'transfer' => 'Bank transfers',
    'takeaway' => 'Takeaway',
    'dining' => 'Dining',
    'party' => 'Party',
    _ => 'Other',
  };
  IconData _icon(String key) => switch (key) {
    'cash' => Icons.payments_outlined,
    'card' => Icons.credit_card,
    'transfer' => Icons.account_balance_outlined,
    'takeaway' => Icons.takeout_dining_outlined,
    'dining' => Icons.restaurant_outlined,
    'party' => Icons.celebration_outlined,
    _ => Icons.more_horiz,
  };
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF3E4),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Wrap(
          spacing: 24,
          runSpacing: 16,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.point_of_sale_rounded, color: Color(0xFFE87736)),
                    SizedBox(width: 10),
                    Text(
                      'GRAND TOTAL SALES',
                      style: TextStyle(
                        color: Color(0xFF26362E),
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  money(summary.totalCents),
                  style: const TextStyle(
                    color: Color(0xFF26362E),
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF26362E),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${summary.orderCount} completed orders',
                style: const TextStyle(
                  color: Color(0xFFFFF3E4),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
      if (summary.orderCount == 0)
        const Padding(
          padding: EdgeInsets.only(top: 16),
          child: Text('No completed orders for this day.'),
        ),
      const SizedBox(height: 20),
      LayoutBuilder(
        builder: (context, box) {
          final keys = [
            'cash',
            'card',
            'transfer',
            if (summary.payment('other').orderCount > 0) 'other',
          ];
          final columns = box.maxWidth >= 1000
              ? keys.length
              : box.maxWidth >= 650
              ? 2
              : 1;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: keys.map((key) {
              final metric = summary.payment(key);
              return SizedBox(
                width: (box.maxWidth - (columns - 1) * 12) / columns,
                child: _panel(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _icon(key),
                            color: key == 'cash'
                                ? AppTheme.posGreen
                                : const Color(0xFFEAA263),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _label(key),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          money(metric.cents),
                          style: const TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${metric.orderCount} orders',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF99A69B),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          );
        },
      ),
      const SizedBox(height: 20),
      _panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Order breakdown',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Counts and net sales for each service type',
              style: TextStyle(fontSize: 12, color: Color(0xFF99A69B)),
            ),
            const SizedBox(height: 16),
            ...summary.orderTypes
                .where((row) => row.label != 'other' || row.orderCount > 0)
                .map(
                  (row) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: [
                        Icon(_icon(row.label), color: AppTheme.posGreen),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _label(row.label),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${row.orderCount} orders',
                                style: const TextStyle(
                                  color: Color(0xFF99A69B),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          money(row.cents),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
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
}
