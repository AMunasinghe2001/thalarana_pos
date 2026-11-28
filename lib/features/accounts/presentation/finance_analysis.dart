import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../admin/presentation/admin_dashboard.dart';
import '../data/business_report.dart';

class FinanceAnalysis extends StatelessWidget {
  const FinanceAnalysis({
    super.key,
    required this.report,
    required this.hourly,
    required this.monthly,
    this.selectedCategory,
    this.onSelectCategory,
  });

  final BusinessReport report;
  final bool hourly, monthly;
  final String? selectedCategory;
  final ValueChanged<String?>? onSelectCategory;

  @override
  Widget build(BuildContext context) {
    final financeNet = report.income - report.expense;
    return DashboardPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Income & expense analysis',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 5),
          const Text(
            'Other income and recorded expenses for the selected period. Sales are excluded from this analysis.',
            style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _Summary(
                label: 'Other income',
                value: report.income,
                color: Colors.lightBlueAccent,
                icon: Icons.add_circle_outline,
              ),
              _Summary(
                label: 'Recorded expenses',
                value: report.expense,
                color: const Color(0xFFEAA263),
                icon: Icons.remove_circle_outline,
              ),
              _Summary(
                label: 'Finance balance',
                value: financeNet,
                color: financeNet < 0 ? Colors.redAccent : AppTheme.posGreen,
                icon: Icons.balance_rounded,
              ),
            ],
          ),
          const SizedBox(height: 22),
          _MovementChart(
            points: report.trend,
            hourly: hourly,
            monthly: monthly,
          ),
          const SizedBox(height: 22),
          LayoutBuilder(
            builder: (context, box) {
              final income = _CategoryRanking(
                title: 'Income by category',
                emptyLabel: 'No other income recorded.',
                rows: report.incomes,
                total: report.income,
                color: Colors.lightBlueAccent,
                selectedCategory: selectedCategory,
                onSelectCategory: onSelectCategory,
              );
              final expense = _CategoryRanking(
                title: 'Expenses by category',
                emptyLabel: 'No expenses recorded.',
                rows: report.expenses,
                total: report.expense,
                color: const Color(0xFFEAA263),
                selectedCategory: selectedCategory,
                onSelectCategory: onSelectCategory,
              );
              if (box.maxWidth < 760) {
                return Column(
                  children: [income, const SizedBox(height: 16), expense],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: income),
                  const SizedBox(width: 16),
                  Expanded(child: expense),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String label;
  final int value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 190),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withValues(alpha: .22)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 21),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(color: Color(0xFF99A69B), fontSize: 11),
            ),
            const SizedBox(height: 4),
            Text(
              money(value),
              style: TextStyle(
                color: color,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _MovementChart extends StatelessWidget {
  const _MovementChart({
    required this.points,
    required this.hourly,
    required this.monthly,
  });

  final List<TrendPoint> points;
  final bool hourly, monthly;

  String _label(DateTime date) {
    if (hourly) return '${date.hour.toString().padLeft(2, '0')}:00';
    if (monthly) {
      return '${date.year}-${date.month.toString().padLeft(2, '0')}';
    }
    return '${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final maximum = points.fold<int>(
      1,
      (value, point) => math.max(value, math.max(point.income, point.expense)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Movement over time',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        const Wrap(
          spacing: 18,
          runSpacing: 6,
          children: [
            _Legend('Other income', Colors.lightBlueAccent),
            _Legend('Expenses', Color(0xFFEAA263)),
          ],
        ),
        const SizedBox(height: 14),
        if (points.isEmpty)
          const SizedBox(
            height: 130,
            child: Center(child: Text('No finance activity in this period.')),
          )
        else
          SizedBox(
            height: 210,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final point in points)
                    SizedBox(
                      width: 72,
                      child: Column(
                        children: [
                          Expanded(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                _bar(
                                  point.income,
                                  maximum,
                                  Colors.lightBlueAccent,
                                ),
                                const SizedBox(width: 5),
                                _bar(
                                  point.expense,
                                  maximum,
                                  const Color(0xFFEAA263),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _label(point.date),
                            style: const TextStyle(
                              color: Color(0xFFB9C3BB),
                              fontSize: 10,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            money(point.income - point.expense),
                            maxLines: 1,
                            overflow: TextOverflow.fade,
                            style: TextStyle(
                              fontSize: 9,
                              color: point.income - point.expense < 0
                                  ? const Color(0xFFEAA263)
                                  : AppTheme.posGreen,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _bar(int value, int maximum, Color color) => Tooltip(
    message: money(value),
    child: Container(
      width: 20,
      height: value == 0 ? 2 : math.max(4, 132 * value / maximum),
      decoration: BoxDecoration(
        color: color.withValues(alpha: value == 0 ? .18 : .85),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
      ),
    ),
  );
}

class _Legend extends StatelessWidget {
  const _Legend(this.label, this.color);
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(fontSize: 11)),
    ],
  );
}

class _CategoryRanking extends StatelessWidget {
  const _CategoryRanking({
    required this.title,
    required this.emptyLabel,
    required this.rows,
    required this.total,
    required this.color,
    this.selectedCategory,
    this.onSelectCategory,
  });

  final String title, emptyLabel;
  final List<ReportBreakdown> rows;
  final int total;
  final Color color;
  final String? selectedCategory;
  final ValueChanged<String?>? onSelectCategory;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Colors.white.withValues(alpha: .06)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 14),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              emptyLabel,
              style: const TextStyle(color: Color(0xFF99A69B)),
            ),
          ),
        for (var i = 0; i < rows.length; i++) ...[
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onSelectCategory == null
                ? null
                : () {
                    final isCurrent = selectedCategory?.toLowerCase() ==
                        rows[i].label.toLowerCase();
                    onSelectCategory!(isCurrent ? null : rows[i].label);
                  },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: selectedCategory?.toLowerCase() ==
                        rows[i].label.toLowerCase()
                    ? color.withValues(alpha: .15)
                    : Colors.transparent,
                border: Border.all(
                  color: selectedCategory?.toLowerCase() ==
                          rows[i].label.toLowerCase()
                      ? color.withValues(alpha: .4)
                      : Colors.transparent,
                ),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 24,
                        child: Text(
                          '${i + 1}'.padLeft(2, '0'),
                          style: TextStyle(color: color, fontWeight: FontWeight.w700),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          rows[i].label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: selectedCategory?.toLowerCase() ==
                                    rows[i].label.toLowerCase()
                                ? Colors.white
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        money(rows[i].amountCents),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: selectedCategory?.toLowerCase() ==
                                  rows[i].label.toLowerCase()
                              ? color
                              : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      const SizedBox(width: 24),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            minHeight: 6,
                            value: total == 0 ? 0 : rows[i].amountCents / total,
                            color: color,
                            backgroundColor: Colors.white.withValues(alpha: .06),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 78,
                        child: Text(
                          '${rows[i].count} entries · ${total == 0 ? '0.0' : (rows[i].amountCents * 100 / total).toStringAsFixed(1)}%',
                          textAlign: TextAlign.right,
                          style: const TextStyle(color: Color(0xFF99A69B), fontSize: 9),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (i != rows.length - 1) const SizedBox(height: 8),
        ],
      ],
    ),
  );
}
