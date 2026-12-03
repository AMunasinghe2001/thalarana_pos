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

/// A single supplier payment recorded on the selected business day.
class DailySupplierPayment {
  const DailySupplierPayment({
    required this.supplierName,
    required this.purchaseNumber,
    required this.invoice,
    required this.method,
    required this.amountCents,
    this.note = '',
  });

  final String supplierName;
  final int purchaseNumber;
  final String invoice;
  final String method;
  final int amountCents;
  final String note;
}

/// A voided / returned customer bill recorded on the selected business day.
class DailyVoidedOrder {
  const DailyVoidedOrder({
    required this.amountCents,
    required this.method,
    required this.reason,
  });

  final int amountCents;
  final String method;
  final String reason;
}

/// A supplier stock return recorded on the selected business day.
class DailySupplierReturn {
  const DailySupplierReturn({
    required this.supplierName,
    required this.returnNumber,
    required this.amountCents,
    this.note = '',
  });

  final String supplierName;
  final int returnNumber;
  final int amountCents;
  final String note;
}

/// Single-day supplementary operational snapshot (supplier payments, returns, voids, cash drawer).
class DailyExtrasSummary {
  const DailyExtrasSummary({
    this.profit = DailyProfitSummary.unavailable,
    this.supplierPayments = const [],
    this.supplierReturns = const [],
    this.voidedOrders = const [],
    this.voidCount = 0,
    this.shiftCount = 0,
    this.openingCashCents = 0,
    this.expectedCashCents = 0,
    this.actualCashCents,
  });

  static const empty = DailyExtrasSummary();

  final DailyProfitSummary profit;
  final List<DailySupplierPayment> supplierPayments;
  final List<DailySupplierReturn> supplierReturns;
  final List<DailyVoidedOrder> voidedOrders;
  final int voidCount;
  final int shiftCount;
  final int openingCashCents;
  final int expectedCashCents;
  final int? actualCashCents;

  int get supplierPaymentsTotalCents =>
      supplierPayments.fold(0, (sum, p) => sum + p.amountCents);
  int get supplierReturnsTotalCents =>
      supplierReturns.fold(0, (sum, r) => sum + r.amountCents);
}

/// Dedicated single-day owner/operator report: what came in, what was paid out,
/// supplier payments, cash drawer snapshot, and realized profit vs net balance.
class DailyReportPanel extends StatefulWidget {
  const DailyReportPanel({
    super.key,
    required this.date,
    required this.report,
    this.topProducts = const [],
    this.extrasSummary,
    this.extrasLoader,
  });

  final DateTime date;
  final BusinessReport report;
  final List<ProductSales> topProducts;
  final DailyExtrasSummary? extrasSummary;
  final Future<DailyExtrasSummary> Function(DateTime date)? extrasLoader;

  @override
  State<DailyReportPanel> createState() => _DailyReportPanelState();
}

class _DailyReportPanelState extends State<DailyReportPanel> {
  late Future<DailyExtrasSummary> _extrasFuture;

  @override
  void initState() {
    super.initState();
    _extrasFuture = _loadExtras();
  }

  @override
  void didUpdateWidget(covariant DailyReportPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.date != widget.date ||
        oldWidget.extrasSummary != widget.extrasSummary ||
        oldWidget.report != widget.report) {
      _extrasFuture = _loadExtras();
    }
  }

  Future<DailyExtrasSummary> _loadExtras() async {
    if (widget.extrasSummary != null) return widget.extrasSummary!;
    if (widget.extrasLoader != null) {
      return await widget.extrasLoader!(widget.date);
    }

    final dayIso = BusinessDate.iso(widget.date);
    final startTs = '$dayIso 00:00:00+05:30';
    final endTs = '$dayIso 23:59:59+05:30';
    final client = Supabase.instance.client;

    final profitFuture = _safe(() async {
      final res = await client.rpc(
        'get_realized_profit_report',
        params: {'p_start': dayIso, 'p_end': dayIso},
      );
      if (res is List && res.isNotEmpty) {
        return DailyProfitSummary.fromJson(
          Map<String, dynamic>.from(res.first as Map),
        );
      }
      return DailyProfitSummary.unavailable;
    }, DailyProfitSummary.unavailable);

    final supplierPaymentsFuture = _safe(() async {
      final rows = await client
          .from('supplier_payments')
          .select(
            'amount,payment_method,note,purchase:supplier_purchases(purchase_number,supplier_invoice,supplier:suppliers(name))',
          )
          .eq('payment_date', dayIso)
          .order('created_at', ascending: false);
      return (rows as List)
          .map((raw) {
            final r = Map<String, dynamic>.from(raw as Map);
            final purchase = r['purchase'] as Map?;
            final supplier = purchase?['supplier'] as Map?;
            return DailySupplierPayment(
              supplierName: supplier?['name']?.toString() ?? 'Supplier',
              purchaseNumber:
                  (purchase?['purchase_number'] as num?)?.toInt() ?? 0,
              invoice: purchase?['supplier_invoice']?.toString().trim() ?? '',
              method: r['payment_method']?.toString() ?? 'cash',
              amountCents: (((r['amount'] as num?)?.toDouble() ?? 0) * 100)
                  .round(),
              note: r['note']?.toString().trim() ?? '',
            );
          })
          .toList(growable: false);
    }, const <DailySupplierPayment>[]);

    final voidsFuture = _safe(() async {
      final rows = await client
          .from('order_voids')
          .select('reason,receipt_snapshot')
          .gte('voided_at', startTs)
          .lte('voided_at', endTs)
          .order('voided_at', ascending: false);
      return (rows as List)
          .map((raw) {
            final r = Map<String, dynamic>.from(raw as Map);
            final snap = r['receipt_snapshot'] as Map?;
            return DailyVoidedOrder(
              amountCents:
                  (((snap?['total_amount'] as num?)?.toDouble() ?? 0) * 100)
                      .round(),
              method: snap?['payment_method']?.toString() ?? 'cash',
              reason: r['reason']?.toString().trim() ?? 'Voided',
            );
          })
          .toList(growable: false);
    }, const <DailyVoidedOrder>[]);

    final supplierReturnsFuture = _safe(() async {
      final rows = await client
          .from('supplier_returns')
          .select('return_number,total_amount,note,supplier:suppliers(name)')
          .eq('return_date', dayIso)
          .order('created_at', ascending: false);
      return (rows as List)
          .map((raw) {
            final r = Map<String, dynamic>.from(raw as Map);
            final supplier = r['supplier'] as Map?;
            return DailySupplierReturn(
              supplierName: supplier?['name']?.toString() ?? 'Supplier',
              returnNumber: (r['return_number'] as num?)?.toInt() ?? 0,
              amountCents:
                  (((r['total_amount'] as num?)?.toDouble() ?? 0) * 100)
                      .round(),
              note: r['note']?.toString().trim() ?? '',
            );
          })
          .toList(growable: false);
    }, const <DailySupplierReturn>[]);

    final shiftsFuture = _safe(() async {
      final rows = await client
          .from('cashier_shifts')
          .select('opening_cash_cents,expected_cash_cents,actual_cash_cents')
          .gte('opened_at', startTs)
          .lte('opened_at', endTs);
      return (rows as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList(growable: false);
    }, const <Map<String, dynamic>>[]);

    final results = await Future.wait([
      profitFuture,
      supplierPaymentsFuture,
      voidsFuture,
      shiftsFuture,
      supplierReturnsFuture,
    ]);

    final voidedOrders = results[2] as List<DailyVoidedOrder>;
    final shifts = results[3] as List<Map<String, dynamic>>;
    final supplierReturns = results[4] as List<DailySupplierReturn>;
    final openingCash = shifts.fold<int>(
      0,
      (s, r) => s + ((r['opening_cash_cents'] as num?)?.toInt() ?? 0),
    );
    final expectedCash = shifts.fold<int>(
      0,
      (s, r) => s + ((r['expected_cash_cents'] as num?)?.toInt() ?? 0),
    );
    final closedShifts = shifts.where((r) => r['actual_cash_cents'] != null);
    final actualCash = closedShifts.isEmpty
        ? null
        : closedShifts.fold<int>(
            0,
            (s, r) => s + ((r['actual_cash_cents'] as num?)?.toInt() ?? 0),
          );

    return DailyExtrasSummary(
      profit: results[0] as DailyProfitSummary,
      supplierPayments: results[1] as List<DailySupplierPayment>,
      supplierReturns: supplierReturns,
      voidedOrders: voidedOrders,
      voidCount: voidedOrders.length,
      shiftCount: shifts.length,
      openingCashCents: openingCash,
      expectedCashCents: expectedCash,
      actualCashCents: actualCash,
    );
  }

  Future<T> _safe<T>(Future<T> Function() action, T fallback) async {
    try {
      return await action();
    } catch (_) {
      return fallback;
    }
  }

  Future<void> _exportPdf(DailyExtrasSummary extras) async {
    final dayIso = BusinessDate.iso(widget.date);
    final report = widget.report;
    final profit = extras.profit;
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
      subtitle:
          'Single-day summary · Voids: ${extras.voidCount} · Discounts: ${money(report.discount)}',
      kpis: [
        ('Net Sales (${report.orderCount} orders)', money(report.sales)),
        ('Other Income', money(report.income)),
        ('Total Inflows', money(report.sales + report.income)),
        ('Expenses / Paid Out', money(report.expense)),
        ('Supplier Payments', money(extras.supplierPaymentsTotalCents)),
        ('Realized Gross Profit', profitLabel),
        ('Net Balance', money(report.net)),
      ],
      tableHeaders: const ['Type', 'Category / Item', 'Details', 'Amount'],
      tableRows: [
        for (final p in report.payments)
          [
            'Payment',
            _label(p.label),
            '${p.count} orders',
            money(p.amountCents),
          ],
        for (final sp in extras.supplierPayments)
          [
            'Supplier Payment',
            sp.supplierName,
            'Purchase #${sp.purchaseNumber} · ${_label(sp.method)}',
            money(sp.amountCents),
          ],
        for (final sr in extras.supplierReturns)
          [
            'Supplier Return',
            sr.supplierName,
            'Return #${sr.returnNumber}${sr.note.isEmpty ? '' : ' · ${sr.note}'}',
            money(sr.amountCents),
          ],
        for (final v in extras.voidedOrders)
          ['Voided Bill', _label(v.method), v.reason, money(v.amountCents)],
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
    'transfer' || 'bank_transfer' => 'Bank transfer',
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

    return FutureBuilder<DailyExtrasSummary>(
      future: _extrasFuture,
      initialData: widget.extrasSummary,
      builder: (context, snapshot) {
        final extras = snapshot.data ?? DailyExtrasSummary.empty;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Daily summary · ${BusinessDate.iso(widget.date)}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: PosPalette.of(context).muted,
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _exportPdf(extras),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: Text('Export PDF'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _summaryCards(report, totalInflows, extras.profit),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (context, box) {
                final sideBySide = box.maxWidth >= 820;
                final incomeCard = _incomeSection(report, incomeEntries);
                final expenseCard = _expenseSection(
                  report,
                  expenseEntries,
                  extras.supplierPayments,
                );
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
            _operationsAndDrawerSection(report, extras),
            const SizedBox(height: 18),
            _returnsAndVoidsSection(extras),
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
        ? 'Apply costing_profit_architecture.sql for cost snapshots'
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
                    style: TextStyle(
                      fontSize: 12,
                      color: PosPalette.of(context).muted,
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
                    style: TextStyle(
                      fontSize: 11,
                      color: PosPalette.of(context).muted,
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
        Text(
          'What came in',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Payment methods, service types, and other income on this day',
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
        ),
        const SizedBox(height: 16),
        Text(
          'BY PAYMENT METHOD',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: AppTheme.posGreen,
          ),
        ),
        const SizedBox(height: 8),
        if (report.payments.isEmpty)
          Text(
            'No completed sales on this day.',
            style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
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
        Text(
          'BY SERVICE TYPE',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: Colors.lightBlueAccent,
          ),
        ),
        const SizedBox(height: 8),
        if (report.orderTypes.isEmpty)
          Text(
            'No service breakdown recorded.',
            style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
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
          Text(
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
    List<DailySupplierPayment> supplierPayments,
  ) => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'What was paid out',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Expenses and supplier payments recorded on this day',
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
        ),
        const SizedBox(height: 16),
        Text(
          'BY CATEGORY',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: AdminDashboard.orange,
          ),
        ),
        const SizedBox(height: 8),
        if (report.expenses.isEmpty)
          Text(
            'No expenses recorded on this day.',
            style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
          )
        else
          for (final e in report.expenses)
            _lineRow(
              e.label,
              '${e.count} ${e.count == 1 ? 'entry' : 'entries'}',
              money(e.amountCents),
              AdminDashboard.orange,
            ),
        if (supplierPayments.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'SUPPLIER PAYMENTS (INCLUDED IN EXPENSES)',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: Colors.amberAccent,
            ),
          ),
          const SizedBox(height: 8),
          for (final sp in supplierPayments)
            _lineRow(
              sp.supplierName,
              'Purchase #${sp.purchaseNumber}${sp.invoice.isEmpty ? '' : ' · Inv ${sp.invoice}'} · ${_label(sp.method)}',
              money(sp.amountCents),
              Colors.amberAccent,
            ),
        ],
        if (expenseEntries.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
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

  Widget _operationsAndDrawerSection(
    BusinessReport report,
    DailyExtrasSummary extras,
  ) => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Day operations & cash drawer',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Voids, discounts, and cashier shift cash reconciliation for this day',
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 14,
          runSpacing: 12,
          children: [
            _miniStat(
              'Voided orders',
              '${extras.voidCount}',
              extras.voidCount > 0 ? Colors.orangeAccent : AppTheme.posGreen,
            ),
            _miniStat(
              'Discounts given',
              money(report.discount),
              Colors.orangeAccent,
            ),
            _miniStat(
              'Cashier shifts',
              extras.shiftCount == 0
                  ? 'No shift'
                  : '${extras.shiftCount} shift(s)',
              Colors.lightBlueAccent,
            ),
            if (extras.shiftCount > 0) ...[
              _miniStat(
                'Opening float',
                money(extras.openingCashCents),
                Colors.lightBlueAccent,
              ),
              _miniStat(
                'Expected cash',
                money(extras.expectedCashCents),
                AppTheme.posGreen,
              ),
              _miniStat(
                'Actual cash',
                extras.actualCashCents == null
                    ? 'Shift open'
                    : money(extras.actualCashCents!),
                extras.actualCashCents == null
                    ? Colors.orangeAccent
                    : AppTheme.posGreen,
              ),
            ],
          ],
        ),
      ],
    ),
  );

  Widget _miniStat(String label, String value, Color color) => Container(
    width: 154,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: PosPalette.of(context).panel,
      border: Border.all(color: PosPalette.of(context).border),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 11),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
      ],
    ),
  );

  Widget _returnsAndVoidsSection(DailyExtrasSummary extras) => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Returns & voids on this day',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Supplier stock returns and voided customer bills recorded on this day',
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
        ),
        const SizedBox(height: 14),
        if (extras.supplierReturns.isEmpty && extras.voidedOrders.isEmpty)
          Text(
            'No stock returns or voided bills on this day.',
            style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
          )
        else ...[
          if (extras.supplierReturns.isNotEmpty) ...[
            Text(
              'SUPPLIER STOCK RETURNS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Colors.amberAccent,
              ),
            ),
            const SizedBox(height: 8),
            for (final sr in extras.supplierReturns)
              _lineRow(
                '${sr.supplierName} · Return #${sr.returnNumber}',
                sr.note.isEmpty ? 'Stock returned to supplier' : sr.note,
                money(sr.amountCents),
                Colors.amberAccent,
              ),
            if (extras.voidedOrders.isNotEmpty) const SizedBox(height: 14),
          ],
          if (extras.voidedOrders.isNotEmpty) ...[
            Text(
              'VOIDED / RETURNED BILLS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Colors.redAccent,
              ),
            ),
            const SizedBox(height: 8),
            for (final v in extras.voidedOrders)
              _lineRow(
                'Voided (${_label(v.method)})',
                v.reason,
                money(v.amountCents),
                Colors.redAccent,
              ),
          ],
        ],
      ],
    ),
  );

  Widget _soldItemsSection() => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Items sold on this day',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Menu items sold during the selected business day',
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
        ),
        const SizedBox(height: 14),
        if (widget.topProducts.isEmpty)
          Text(
            'No items sold on this day.',
            style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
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
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: PosPalette.of(context).muted,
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
