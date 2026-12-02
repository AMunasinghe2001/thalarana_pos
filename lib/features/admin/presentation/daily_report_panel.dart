import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../accounts/data/business_report.dart';
import 'admin_dashboard.dart';
import 'reports/report_widgets.dart';

/// Snapshot of realized gross profit for a single business day.
class DailyProfitSummary {
  const DailyProfitSummary({
    required this.knownCostCents,
    required this.unknownLines,
    required this.realizedProfitCents,
    this.available = true,
  });

  static const unavailable = DailyProfitSummary(
    knownCostCents: 0,
    unknownLines: 0,
    realizedProfitCents: null,
    available: false,
  );

  final int knownCostCents;
  final int unknownLines;
  final int? realizedProfitCents;
  final bool available;

  factory DailyProfitSummary.fromJson(Map<String, dynamic> row) {
    int toCents(Object? v) => (((v as num?)?.toDouble() ?? 0) * 100).round();
    final profitRaw = row['realized_profit'];
    return DailyProfitSummary(
      knownCostCents: toCents(row['known_cost']),
      unknownLines: (row['unknown_lines'] as num?)?.toInt() ?? 0,
      realizedProfitCents: profitRaw == null ? null : toCents(profitRaw),
      available: true,
    );
  }
}

/// Dedicated single-day owner/operator report: what came in, what was paid out,
/// and realized profit vs net accounting balance.
class DailyReportPanel extends StatefulWidget {
  const DailyReportPanel({
    super.key,
    required this.date,
    required this.report,
    this.topProducts = const [],
    this.profitSummary,
    this.profitLoader,
  });

  final DateTime date;
  final BusinessReport report;
  final List<ProductSales> topProducts;
  final DailyProfitSummary? profitSummary;
  final Future<DailyProfitSummary> Function(DateTime date)? profitLoader;

  @override
  State<DailyReportPanel> createState() => _DailyReportPanelState();
}

class _DailyReportPanelState extends State<DailyReportPanel> {
  late Future<DailyProfitSummary> _profitFuture;

  @override
  void initState() {
    super.initState();
    _profitFuture = _loadProfit();
  }

  @override
  void didUpdateWidget(covariant DailyReportPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.date != widget.date ||
        oldWidget.profitSummary != widget.profitSummary ||
        oldWidget.report != widget.report) {
      _profitFuture = _loadProfit();
    }
  }

  Future<DailyProfitSummary> _loadProfit() async {
    if (widget.profitSummary != null) return widget.profitSummary!;
    try {
      if (widget.profitLoader != null) {
        return await widget.profitLoader!(widget.date);
      }
      final dayIso = BusinessDate.iso(widget.date);
      final res = await Supabase.instance.client.rpc(
        'get_realized_profit_report',
        params: {'p_start': dayIso, 'p_end': dayIso},
      );
      if (res is List && res.isNotEmpty) {
        return DailyProfitSummary.fromJson(
          Map<String, dynamic>.from(res.first as Map),
        );
      }
    } catch (_) {
      // Missing RPC or offline mode: surface N/A instead of faking profit.
    }
    return DailyProfitSummary.unavailable;
  }

  Future<void> _exportPdf(DailyProfitSummary profit) async {
    final dayIso = BusinessDate.iso(widget.date);
    final report = widget.report;
    final profitLabel = !profit.available
        ? 'N/A'
        : profit.realizedProfitCents != null
        ? money(profit.realizedProfitCents!)
        : 'N/A (${profit.unknownLines} uncosted lines)';

    final expenseEntries = report.entries
        .where((e) => e.type == 'expense' && !e.voided)
        .toList(growable: false);

    final path = await exportReportPdf(
      filePrefix: 'daily_report_$dayIso',
      title: 'Daily Business Report — $dayIso',
      subtitle: 'Single-day summary of income, payouts, and profit',
      kpis: [
        ('Net Sales (${report.orderCount} orders)', money(report.sales)),
        ('Other Income', money(report.income)),
        ('Total Inflows', money(report.sales + report.income)),
        ('Expenses / Paid Out', money(report.expense)),
        ('Realized Gross Profit', profitLabel),
        ('Net Balance', money(report.net)),
      ],
      tableHeaders: const ['Type', 'Category / Item', 'Note / Qty', 'Amount'],
      tableRows: [
        for (final p in report.payments)
          ['Payment', _label(p.label), '${p.count} orders', money(p.amountCents)],
        for (final e in expenseEntries)
          [
            'Expense',
            e.category,
            e.note.isEmpty ? '-' : e.note,
            money(e.amountCents),
          ],
        for (final item in widget.topProducts)
          [
            'Item Sold',
            item.name,
            '${item.quantity} sold',
            money(item.amountCents),
          ],
      ],
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Daily PDF saved: $path')));
  }

  String _label(String key) => switch (key) {
    'cash' => 'Cash',
    'card' => 'Card',
    'transfer' => 'Bank transfer',
    'takeaway' => 'Takeaway',
    'dining' => 'Dining',
    'party' => 'Party',
    _ => 'Other',
  };

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final totalInflows = report.sales + report.income;
    final incomeEntries = report.entries
        .where((e) => e.type == 'income' && !e.voided)
        .toList(growable: false);
    final expenseEntries = report.entries
        .where((e) => e.type == 'expense' && !e.voided)
        .toList(growable: false);

    return FutureBuilder<DailyProfitSummary>(
      future: _profitFuture,
      initialData: widget.profitSummary,
      builder: (context, snapshot) {
        final profit = snapshot.data ?? DailyProfitSummary.unavailable;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Daily summary · ${BusinessDate.iso(widget.date)}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFB8C4BB),
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _exportPdf(profit),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: const Text('Export PDF'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _summaryCards(report, totalInflows, profit),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (context, box) {
                final sideBySide = box.maxWidth >= 820;
                final incomeCard = _incomeSection(report, incomeEntries);
                final expenseCard = _expenseSection(report, expenseEntries);
                if (sideBySide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: incomeCard),
                      const SizedBox(width: 18),
                      Expanded(child: expenseCard),
                    ],
                  );
                }
                return Column(
                  children: [
                    incomeCard,
                    const SizedBox(height: 18),
                    expenseCard,
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            _soldItemsSection(),
          ],
        );
      },
    );
  }

  Widget _summaryCards(
    BusinessReport report,
    int totalInflows,
    DailyProfitSummary profit,
  ) {
    final profitValue = !profit.available
        ? 'N/A'
        : profit.realizedProfitCents != null
        ? money(profit.realizedProfitCents!)
        : 'N/A';
    final profitNote = !profit.available
        ? 'Costing data unavailable'
        : profit.realizedProfitCents != null
        ? 'Known cost ${money(profit.knownCostCents)}'
        : '${profit.unknownLines} line(s) missing cost · Known ${money(profit.knownCostCents)}';

    final cards = [
      (
        'Net sales',
        money(report.sales),
        '${report.orderCount} completed · ${money(report.discount)} discounts',
        Icons.payments_outlined,
        AppTheme.posGreen,
      ),
      (
        'Other income',
        money(report.income),
        'Total inflows ${money(totalInflows)}',
        Icons.add_circle_outline,
        Colors.lightBlueAccent,
      ),
      (
        'Expenses / paid out',
        money(report.expense),
        '${report.expenses.length} categories',
        Icons.account_balance_wallet_outlined,
        AdminDashboard.orange,
      ),
      (
        'Realized gross profit',
        profitValue,
        profitNote,
        Icons.trending_up_rounded,
        profit.realizedProfitCents != null && profit.realizedProfitCents! < 0
            ? Colors.redAccent
            : AppTheme.posGreen,
      ),
      (
        'Net balance',
        money(report.net),
        'Sales + other income − expenses',
        Icons.balance_rounded,
        report.net < 0 ? Colors.redAccent : AppTheme.posGreen,
      ),
    ];

    return Wrap(
      spacing: 14,
      runSpacing: 14,
      children: [
        for (final c in cards)
          SizedBox(
            width: 235,
            child: DashboardPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(c.$4, color: c.$5),
                  const SizedBox(height: 12),
                  Text(
                    c.$1,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF99A69B),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      c.$2,
                      style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                        color: c.$5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    c.$3,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF99A69B),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _incomeSection(
    BusinessReport report,
    List<FinanceEntry> incomeEntries,
  ) => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'What came in',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        const Text(
          'Payment methods, service types, and other income on this day',
          style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
        ),
        const SizedBox(height: 16),
        const Text(
          'BY PAYMENT METHOD',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: AppTheme.posGreen,
          ),
        ),
        const SizedBox(height: 8),
        if (report.payments.isEmpty)
          const Text(
            'No completed sales on this day.',
            style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
          )
        else
          for (final p in report.payments)
            _lineRow(
              _label(p.label),
              '${p.count} orders',
              money(p.amountCents),
              AppTheme.posGreen,
            ),
        const SizedBox(height: 14),
        const Text(
          'BY SERVICE TYPE',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: Colors.lightBlueAccent,
          ),
        ),
        const SizedBox(height: 8),
        if (report.orderTypes.isEmpty)
          const Text(
            'No service breakdown recorded.',
            style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
          )
        else
          for (final s in report.orderTypes)
            _lineRow(
              _label(s.label),
              '${s.count} orders',
              money(s.amountCents),
              Colors.lightBlueAccent,
            ),
        if (incomeEntries.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text(
            'OTHER INCOME ENTRIES',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: Colors.lightBlueAccent,
            ),
          ),
          const SizedBox(height: 8),
          for (final e in incomeEntries)
            _lineRow(
              e.category,
              e.note.isEmpty ? 'Recorded income' : e.note,
              money(e.amountCents),
              Colors.lightBlueAccent,
            ),
        ],
      ],
    ),
  );

  Widget _expenseSection(
    BusinessReport report,
    List<FinanceEntry> expenseEntries,
  ) => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'What was paid out',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        const Text(
          'Expenses and supplier/cash payouts recorded on this day',
          style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
        ),
        const SizedBox(height: 16),
        const Text(
          'BY CATEGORY',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: AdminDashboard.orange,
          ),
        ),
        const SizedBox(height: 8),
        if (report.expenses.isEmpty)
          const Text(
            'No expenses recorded on this day.',
            style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
          )
        else
          for (final e in report.expenses)
            _lineRow(
              e.label,
              '${e.count} ${e.count == 1 ? 'entry' : 'entries'}',
              money(e.amountCents),
              AdminDashboard.orange,
            ),
        if (expenseEntries.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text(
            'ITEMIZED PAYOUTS',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: AdminDashboard.orange,
            ),
          ),
          const SizedBox(height: 8),
          for (final e in expenseEntries)
            _lineRow(
              e.category,
              e.note.isEmpty ? 'No note' : e.note,
              money(e.amountCents),
              AdminDashboard.orange,
            ),
        ],
      ],
    ),
  );

  Widget _soldItemsSection() => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Items sold on this day',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        const Text(
          'Menu items sold during the selected business day',
          style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
        ),
        const SizedBox(height: 14),
        if (widget.topProducts.isEmpty)
          const Text(
            'No items sold on this day.',
            style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
          )
        else
          for (final item in widget.topProducts)
            _lineRow(
              item.name,
              '${item.quantity} sold',
              money(item.amountCents),
              AppTheme.posGreen,
            ),
      ],
    ),
  );

  Widget _lineRow(String title, String subtitle, String amount, Color color) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF99A69B),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              amount,
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      );
}
