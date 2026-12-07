import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/data/app_data_sync.dart';
import '../../../core/theme/app_theme.dart';
import '../../accounts/data/business_report.dart';
import '../data/admin_profile_model.dart';
import '../data/admin_profile_repository.dart';
import 'business_trend_chart.dart';
import 'supplier_due_alerts_panel.dart';
import 'dashboard_action_helpers.dart';
import '../../pos/data/repositories/pending_fulfillment_store.dart';
import '../../pos/data/repositories/pending_handover_summary.dart';
import '../../pos/data/repositories/unpaid_bill_repository.dart';
import '../../inventory/data/inventory_repository.dart';

class DashboardPanel extends StatelessWidget {
  const DashboardPanel({
    super.key,
    required this.child,
    this.color,
    this.compact = false,
  });
  final Widget child;
  final Color? color;
  final bool compact;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: MediaQuery.disableAnimationsOf(context)
        ? const Duration(milliseconds: 1)
        : const Duration(milliseconds: 180),
    curve: Curves.easeOutCubic,
    padding: EdgeInsets.all(compact ? 12 : 16),
    decoration: BoxDecoration(
      color: color ?? PosPalette.of(context).panel,
      borderRadius: BorderRadius.circular(compact ? 14 : 16),
      border: Border.all(color: PosPalette.of(context).border),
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
    this.itemMovement = const [],
    this.categoryMovement = const [],
    this.salesMovementError,
    this.supplierDueSummary,
    this.onOpenSuppliers,
    this.onOpenSupplier,
    this.onOpenLowStock,
    this.onOpenExpiry,
    this.onOpenWastage,
    this.onOpenValuation,
    this.onOpenUnpaidBills,
    this.onOpenCashDrawer,
    this.onOpenVoidsDiscounts,
    this.onOpenPendingHandovers,
    this.onOpenCashierComparison,
  });
  final BusinessReport report;
  final bool monthly, hourly;
  final List<ProductSales> topProducts;
  final String? topProductsError;
  final List<ProductSales> itemMovement, categoryMovement;
  final String? salesMovementError;
  final SupplierDueSummary? supplierDueSummary;
  final VoidCallback? onOpenSuppliers;
  final void Function(String supplierId, DateTime purchaseDate)? onOpenSupplier;
  final VoidCallback? onOpenLowStock, onOpenWastage;
  final ValueChanged<int>? onOpenExpiry;
  final VoidCallback? onOpenValuation, onOpenUnpaidBills, onOpenCashDrawer;
  final VoidCallback? onOpenVoidsDiscounts, onOpenPendingHandovers;
  final VoidCallback? onOpenCashierComparison;
  static const orange = Color(0xFFEAA263);
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final palette = PosPalette.of(context);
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
          palette.accent,
        ),
        (
          'Other income',
          money(report.income),
          Icons.add_circle_outline,
          palette.dark ? Colors.lightBlueAccent : const Color(0xFF0879A6),
        ),
        (
          'Total income',
          money(report.sales + report.income),
          Icons.account_balance_wallet_outlined,
          palette.accent,
        ),
        (
          'Completed orders',
          '${report.orderCount}',
          Icons.receipt_long_outlined,
          palette.dark ? Colors.lightBlueAccent : const Color(0xFF0879A6),
        ),
        (
          'Expenses',
          money(report.expense),
          Icons.account_balance_wallet_outlined,
          palette.dark ? orange : const Color(0xFFB65A1D),
        ),
        (
          'Net balance',
          money(report.net),
          Icons.balance_rounded,
          report.net < 0
              ? (palette.dark ? Colors.redAccent : const Color(0xFFB42318))
              : palette.accent,
        ),
        (
          'Gross sales',
          money(report.grossSalesBeforeDiscount),
          Icons.point_of_sale_outlined,
          palette.accent,
        ),
        (
          'Discounts',
          money(report.discount),
          Icons.discount_outlined,
          palette.dark ? Colors.orangeAccent : const Color(0xFFB65A1D),
        ),
        (
          'Average order value',
          money(report.averageBill),
          Icons.receipt_long_outlined,
          palette.dark ? Colors.lightBlueAccent : const Color(0xFF0879A6),
        ),
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ActionNeededPanel(
            onOpenSuppliers: onOpenSuppliers,
            onOpenLowStock: onOpenLowStock,
            onOpenExpiry: onOpenExpiry,
            onOpenWastage: onOpenWastage,
            onOpenValuation: onOpenValuation,
            onOpenUnpaidBills: onOpenUnpaidBills,
            onOpenCashDrawer: onOpenCashDrawer,
            onOpenVoidsDiscounts: onOpenVoidsDiscounts,
            onOpenPendingHandovers: onOpenPendingHandovers,
            onOpenCashierComparison: onOpenCashierComparison,
          ),
          const SizedBox(height: 18),
          SupplierDueAlertsPanel(
            initialSummary: supplierDueSummary,
            onOpenSupplier: onOpenSupplier,
            margin: const EdgeInsets.only(bottom: 18),
          ),
          DashboardPanel(
            child: BusinessTrendChart(
              points: report.trend,
              monthly: monthly,
              hourly: hourly,
            ),
          ),
          const SizedBox(height: 14),
          _salesMovement(),
          const SizedBox(height: 14),
          _topExpenses(context),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: stats
                .map(
                  (stat) => SizedBox(
                    width: width,
                    child: DashboardPanel(
                      compact: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: stat.$4.withValues(alpha: .12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(stat.$3, size: 17, color: stat.$4),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            stat.$1,
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.muted,
                            ),
                          ),
                          const SizedBox(height: 3),
                          SizedBox(
                            width: double.infinity,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                stat.$2,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: stat.$4,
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
          const SizedBox(height: 14),
          if (box.maxWidth >= 780)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _payments(context)),
                  const SizedBox(width: 14),
                  Expanded(child: _orders(context)),
                ],
              ),
            )
          else ...[
            _payments(context),
            const SizedBox(height: 14),
            _orders(context),
          ],
          const SizedBox(height: 14),
          Text(
            'Net balance = completed net sales + other income − recorded expenses. This is not stock-cost profit.',
            style: TextStyle(color: palette.muted, fontSize: 11, height: 1.5),
          ),
        ],
      );
    },
  );

  Widget _salesMovement() => LayoutBuilder(
    builder: (context, box) {
      final sideBySide = box.maxWidth >= 900;
      final items = _MovementPanel(
        title: 'Item-wise sales movement',
        description: 'Fast-moving and slow-moving menu items',
        values: itemMovement,
        error: salesMovementError,
      );
      final categories = _MovementPanel(
        title: 'Category-wise sales movement',
        description: 'Fast-moving and slow-moving categories',
        values: categoryMovement,
        error: salesMovementError,
      );
      return sideBySide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: items),
                const SizedBox(width: 18),
                Expanded(child: categories),
              ],
            )
          : Column(children: [items, const SizedBox(height: 18), categories]);
    },
  );
  Widget _topExpenses(BuildContext context) => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Highest expenses',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 5),
        Text(
          'Expense categories ranked by total spent in the selected period',
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 11),
        ),
        const SizedBox(height: 18),
        if (report.expenses.isEmpty)
          Text(
            'No recorded expenses in this period.',
            style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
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

  Widget _payments(BuildContext context) => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Payment mix',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 120,
          child: Center(
            child: SizedBox.square(
              dimension: 120,
              child: CustomPaint(
                painter: _PaymentPainter(
                  report.payments,
                  trackColor: PosPalette.of(context).border,
                ),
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
                      Text(
                        'orders',
                        style: TextStyle(
                          color: PosPalette.of(context).muted,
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
        const SizedBox(height: 12),
        if (report.payments.isEmpty)
          const Text('No completed sales.')
        else
          for (var i = 0; i < report.payments.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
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
                          style: TextStyle(
                            fontSize: 10,
                            color: PosPalette.of(context).muted,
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
  Widget _orders(BuildContext context) => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Orders by service',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          'Completed orders in the selected period',
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 11),
        ),
        const SizedBox(height: 18),
        if (report.orderTypes.isEmpty)
          const Text('No completed orders.')
        else
          for (final row in report.orderTypes)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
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
                        style: TextStyle(
                          color: PosPalette.of(context).muted,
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
                    backgroundColor: PosPalette.of(context).border,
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

class _ActionNeededPanel extends StatefulWidget {
  const _ActionNeededPanel({
    this.onOpenSuppliers,
    this.onOpenLowStock,
    this.onOpenExpiry,
    this.onOpenWastage,
    this.onOpenValuation,
    this.onOpenUnpaidBills,
    this.onOpenCashDrawer,
    this.onOpenVoidsDiscounts,
    this.onOpenPendingHandovers,
    this.onOpenCashierComparison,
  });

  final VoidCallback? onOpenSuppliers;
  final VoidCallback? onOpenLowStock, onOpenWastage;
  final ValueChanged<int>? onOpenExpiry;
  final VoidCallback? onOpenValuation, onOpenUnpaidBills, onOpenCashDrawer;
  final VoidCallback? onOpenVoidsDiscounts, onOpenPendingHandovers;
  final VoidCallback? onOpenCashierComparison;

  @override
  State<_ActionNeededPanel> createState() => _ActionNeededPanelState();
}

class _ActionNeededPanelState extends State<_ActionNeededPanel> {
  late Future<_ActionNeededData> _data;
  late final AppAutoRefresh _refresh;

  @override
  void initState() {
    super.initState();
    _data = _load();
    _refresh = AppAutoRefresh(
      areas: {
        AppDataArea.menu,
        AppDataArea.orders,
        AppDataArea.suppliers,
        AppDataArea.shifts,
      },
      refresh: () {
        if (mounted) {
          setState(() {
            _data = _load();
          });
        }
      },
      canRefresh: () => mounted,
      canPoll: () => mounted,
    );
  }

  @override
  void dispose() {
    _refresh.dispose();
    super.dispose();
  }

  Future<_ActionNeededData> _load() async {
    final client = Supabase.instance.client;
    final errors = <String>[];
    final profile =
        await _safe(
          'Alert settings',
          () => AdminProfileRepository(client).fetchProfile(),
          errors,
        ) ??
        const AdminProfile();
    final today = BusinessDate.today();
    final expiryEnd = today.add(Duration(days: profile.expiryWarningDays));
    final supplierSummaryFuture = _safe(
      'Supplier dues',
      () => fetchSupplierDueSummary(
        client: client,
        today: today,
        creditDays: profile.supplierCreditDays,
      ),
      errors,
    );
    final values = await Future.wait<Object?>([
      _safe('Low stock', () async {
        final rows = await client
            .from('items')
            .select('id')
            .not('stock_quantity', 'is', null)
            .lte('stock_quantity', profile.lowStockThreshold);
        return rows.length;
      }, errors),
      _safe('Expiry', () async {
        final lines = <Map<String, dynamic>>[];
        for (var offset = 0; ; offset += 500) {
          final page = await client
              .from('goods_received_note_lines')
              .select('purchase_item_id')
              .gte('expiry_date', BusinessDate.iso(today))
              .lte('expiry_date', BusinessDate.iso(expiryEnd))
              .range(offset, offset + 499);
          lines.addAll(page.map((row) => Map<String, dynamic>.from(row)));
          if (page.length < 500) break;
        }
        if (lines.isEmpty) return 0;
        final batches = <Map<String, dynamic>>[];
        for (var offset = 0; ; offset += 500) {
          final page = await client
              .from('item_stock_price_batches')
              .select('supplier_purchase_item_id,remaining_quantity')
              .not('supplier_purchase_item_id', 'is', null)
              .gt('remaining_quantity', 0)
              .range(offset, offset + 499);
          batches.addAll(page.map((row) => Map<String, dynamic>.from(row)));
          if (page.length < 500) break;
        }
        return activeExpiringBatchCount(lines, batches);
      }, errors),
      _safe('Unpaid bills', () async {
        return (await UnpaidBillRepository(client).pendingSummary()).totalCents;
      }, errors),
      _safe('Cash drawer', () async {
        final row = await client.rpc('get_current_cashier_shift');
        if (row == null) return (hasShift: false, cents: 0);
        final shift = Map<String, dynamic>.from(row as Map);
        return (
          hasShift: shift['closed_at'] == null,
          cents: ((shift['expected_cash_cents'] as num?) ?? 0).toInt(),
        );
      }, errors),
      _safe('Monthly wastage', () async {
        final range = ReportRange.forPeriod(ReportPeriod.month, today);
        final lines = await InventoryRepository(client).fetchWastage(range);
        return WastageSummary.fromLines(lines);
      }, errors),
      _safe('Stock valuation', () async {
        final rows = await client.rpc('get_stock_valuation_report');
        var cost = 0, retail = 0;
        for (final row in rows as List) {
          final values = row as Map;
          cost += (((values['cost_value'] as num?)?.toDouble() ?? 0) * 100)
              .round();
          retail += (((values['retail_value'] as num?)?.toDouble() ?? 0) * 100)
              .round();
        }
        return (cost: cost, retail: retail);
      }, errors),
      _safe('Voided orders', () async {
        final start = BusinessDate.iso(today);
        final rows = await client
            .from('order_voids')
            .select('id')
            .gte('voided_at', '$start 00:00:00+05:30');
        return rows.length;
      }, errors),
      _safe('Discounts', () async {
        final start = BusinessDate.iso(today);
        final rows = await client
            .from('orders')
            .select('discount_amount')
            .eq('status', 'completed')
            .gte('created_at', '$start 00:00:00+05:30');
        return rows.fold<int>(
          0,
          (sum, row) =>
              sum +
              (((row['discount_amount'] as num?)?.toDouble() ?? 0) * 100)
                  .round(),
        );
      }, errors),
      _safe('Pending handovers', () async {
        final store = PendingFulfillmentStore();
        await store.clearOld();
        final local = await store.pending();
        final bills = await UnpaidBillRepository(client).pending();
        return pendingHandoverCounts(local, bills);
      }, errors),
      _safe('Cash reconciliation', () async {
        final start = '${BusinessDate.iso(today)}T00:00:00+05:30';
        final end =
            '${BusinessDate.iso(today.add(const Duration(days: 1)))}T00:00:00+05:30';
        final rows = await client
            .from('cashier_shifts')
            .select('expected_cash_cents,actual_cash_cents')
            .gte('closed_at', start)
            .lt('closed_at', end)
            .not('actual_cash_cents', 'is', null);
        var counted = 0, mismatched = 0, overCents = 0, shortCents = 0;
        for (final row in rows) {
          final expected = row['expected_cash_cents'] as num?;
          final actual = row['actual_cash_cents'] as num?;
          if (expected == null || actual == null) continue;
          counted++;
          final variance = actual.toInt() - expected.toInt();
          if (variance > 0) {
            mismatched++;
            overCents += variance;
          } else if (variance < 0) {
            mismatched++;
            shortCents += -variance;
          }
        }
        return (
          counted: counted,
          mismatched: mismatched,
          overCents: overCents,
          shortCents: shortCents,
        );
      }, errors),
      _safe('Cashier sales', () async {
        final result = await client.rpc(
          'get_cashier_sales_report',
          params: {
            'p_start': BusinessDate.iso(today),
            'p_end': BusinessDate.iso(today),
          },
        );
        final rows = (result as List)
            .map((row) => Map<String, dynamic>.from(row as Map))
            .where((row) => row['cashier_id'] != null)
            .toList();
        rows.sort(
          (a, b) => ((b['net_sales_cents'] as num?)?.toInt() ?? 0).compareTo(
            (a['net_sales_cents'] as num?)?.toInt() ?? 0,
          ),
        );
        if (rows.isEmpty) return (name: '', netSalesCents: 0, orders: 0);
        final top = rows.first;
        final id = top['cashier_id'].toString();
        var name = id.length <= 8 ? 'ID: $id' : 'ID: ${id.substring(0, 8)}';
        try {
          final names = await client.rpc(
            'get_cashier_shift_names',
            params: {
              'p_user_ids': [id],
            },
          );
          if (names is List && names.isNotEmpty) {
            final displayName = (names.first as Map)['display_name']
                ?.toString()
                .trim();
            if (displayName != null && displayName.isNotEmpty) {
              name = displayName;
            }
          }
        } catch (_) {
          // The short staff ID is still a useful fallback label.
        }
        return (
          name: name,
          netSalesCents: (top['net_sales_cents'] as num?)?.toInt() ?? 0,
          orders: (top['order_count'] as num?)?.toInt() ?? 0,
        );
      }, errors),
    ]);
    final supplierSummary = await supplierSummaryFuture;
    final drawer = values[3] as ({bool hasShift, int cents})?;
    final pending = values[8] as ({int total, int takeaway})?;
    final valuation = values[5] as ({int cost, int retail})?;
    final wastage = values[4] as WastageSummary?;
    final reconciliation =
        values[9]
            as ({int counted, int mismatched, int overCents, int shortCents})?;
    final cashierTopResult =
        values[10] as ({String name, int netSalesCents, int orders})?;
    final cashierTop = cashierTopResult == null || cashierTopResult.name.isEmpty
        ? null
        : cashierTopResult;
    return _ActionNeededData(
      lowStock: values[0] as int?,
      expiringSoon: values[1] as int?,
      expiryWarningDays: profile.expiryWarningDays,
      unpaidCents: values[2] as int?,
      supplierDueCents: supplierSummary?.totalDueCents,
      supplierOverdueCount: supplierSummary?.overdueCount,
      supplierDueTodayCount: supplierSummary?.dueTodayCount,
      expectedCashCents: drawer == null
          ? null
          : drawer.hasShift
          ? drawer.cents
          : null,
      cashDrawerAvailable: drawer != null,
      wastageUnits: wastage?.totalUnits,
      wastageKnownCostCents: wastage?.knownCostCents,
      wastageUnknownCostUnits: wastage?.unknownCostUnits,
      stockCostCents: valuation?.cost,
      stockRetailCents: valuation?.retail,
      voidsToday: values[6] as int?,
      pendingOrders: pending?.total,
      discountTodayCents: values[7] as int?,
      pendingTakeaways: pending?.takeaway,
      countedCashShifts: reconciliation?.counted,
      cashMismatchedShifts: reconciliation?.mismatched,
      cashOverCents: reconciliation?.overCents,
      cashShortCents: reconciliation?.shortCents,
      cashierTop: cashierTop,
      cashierSalesAvailable: errors.contains('Cashier sales') == false,
      errors: errors,
    );
  }

  Future<T?> _safe<T>(
    String label,
    Future<T> Function() action,
    List<String> errors,
  ) => loadActionMetric(label, action, errors);

  @override
  Widget build(BuildContext context) => FutureBuilder<_ActionNeededData>(
    future: _data,
    builder: (context, snapshot) {
      if (!snapshot.hasData) return const SizedBox.shrink();
      final data = snapshot.data!;
      final tiles = [
        ActionNeededTile(
          Icons.warning_amber_rounded,
          Colors.orangeAccent,
          'Low stock',
          data.lowStock == null
              ? 'Unavailable'
              : '${data.lowStock} item${data.lowStock == 1 ? '' : 's'} need replenishing',
          onTap: data.lowStock == null ? null : widget.onOpenLowStock,
        ),
        ActionNeededTile(
          Icons.event_busy_outlined,
          Colors.amberAccent,
          'Expiry within ${data.expiryWarningDays} days',
          data.expiringSoon == null
              ? 'Unavailable'
              : '${data.expiringSoon} batch${data.expiringSoon == 1 ? '' : 'es'} need checking',
          onTap: data.expiringSoon == null || widget.onOpenExpiry == null
              ? null
              : () => widget.onOpenExpiry!(data.expiryWarningDays),
        ),
        ActionNeededTile(
          Icons.delete_sweep_outlined,
          (data.wastageUnknownCostUnits ?? 0) > 0
              ? Colors.orangeAccent
              : Colors.deepOrangeAccent,
          'Monthly wastage',
          data.wastageUnits == null
              ? 'Unavailable'
              : data.wastageUnits == 0
              ? 'No wastage recorded this month'
              : '${data.wastageUnits} units · Est. known cost ${money(data.wastageKnownCostCents ?? 0)} · ${data.wastageUnknownCostUnits} units uncosted',
          onTap: data.wastageUnits == null ? null : widget.onOpenWastage,
        ),
        ActionNeededTile(
          Icons.inventory_2_outlined,
          Colors.lightBlueAccent,
          'Stock valuation',
          data.stockCostCents == null || data.stockRetailCents == null
              ? 'Unavailable'
              : 'Cost ${money(data.stockCostCents!)} · Retail ${money(data.stockRetailCents!)}',
          onTap: data.stockCostCents == null || data.stockRetailCents == null
              ? null
              : widget.onOpenValuation,
        ),
        ActionNeededTile(
          Icons.receipt_long_outlined,
          Colors.lightBlueAccent,
          'Unpaid bills',
          data.unpaidCents == null
              ? 'Unavailable'
              : data.unpaidCents == 0
              ? 'No unpaid balance'
              : money(data.unpaidCents!),
          onTap: data.unpaidCents == null ? null : widget.onOpenUnpaidBills,
        ),
        ActionNeededTile(
          Icons.storefront_outlined,
          (data.supplierOverdueCount ?? 0) > 0
              ? Colors.redAccent
              : (data.supplierDueTodayCount ?? 0) > 0
              ? Colors.orangeAccent
              : (data.supplierDueCents ?? 0) > 0
              ? Colors.lightBlueAccent
              : AppTheme.posGreen,
          'Supplier dues',
          data.supplierDueCents == null
              ? 'Unavailable'
              : data.supplierDueCents == 0
              ? 'No unpaid supplier dues'
              : (data.supplierOverdueCount ?? 0) > 0 ||
                    (data.supplierDueTodayCount ?? 0) > 0
              ? '${data.supplierOverdueCount} overdue · ${data.supplierDueTodayCount} due today · ${money(data.supplierDueCents!)}'
              : '${money(data.supplierDueCents!)} upcoming (3d terms)',
          onTap: data.supplierDueCents == null ? null : widget.onOpenSuppliers,
        ),
        ActionNeededTile(
          Icons.point_of_sale_outlined,
          (data.cashMismatchedShifts ?? 0) > 0
              ? Colors.redAccent
              : AppTheme.posGreen,
          'Cash drawer',
          data.cashDrawerAvailable
              ? cashDrawerAlertText(
                  data.expectedCashCents,
                  countedShifts: data.countedCashShifts,
                  mismatchedShifts: data.cashMismatchedShifts,
                  overCents: data.cashOverCents,
                  shortCents: data.cashShortCents,
                )
              : 'Unavailable',
          onTap: data.cashDrawerAvailable ? widget.onOpenCashDrawer : null,
        ),
        ActionNeededTile(
          Icons.groups_2_outlined,
          AppTheme.posGreen,
          'Top cashier today',
          !data.cashierSalesAvailable
              ? 'Unavailable · check cashier sales setup'
              : data.cashierTop == null
              ? 'No cashier-attributed sales yet'
              : '${data.cashierTop!.name} · ${money(data.cashierTop!.netSalesCents)} · ${data.cashierTop!.orders} orders',
          onTap: data.cashierSalesAvailable
              ? widget.onOpenCashierComparison
              : null,
        ),
        ActionNeededTile(
          Icons.block_outlined,
          Colors.orangeAccent,
          'Voids / discounts today',
          data.voidsToday == null || data.discountTodayCents == null
              ? 'Unavailable'
              : '${data.voidsToday} voided · ${money(data.discountTodayCents!)} discounts',
          onTap: data.voidsToday == null || data.discountTodayCents == null
              ? null
              : widget.onOpenVoidsDiscounts,
        ),
        ActionNeededTile(
          Icons.restaurant_outlined,
          Colors.purpleAccent,
          'Pending handovers',
          data.pendingOrders == null
              ? 'Unavailable'
              : '${data.pendingOrders} pending · ${data.pendingTakeaways} takeaway (local + unpaid)',
          onTap: data.pendingOrders == null
              ? null
              : widget.onOpenPendingHandovers,
        ),
      ];
      return DashboardPanel(
        color: PosPalette.of(context).bar,
        compact: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.priority_high_rounded, color: Colors.orangeAccent),
                SizedBox(width: 10),
                Text(
                  'Action needed',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              'Stock, cash, sales and other items that need attention.',
              style: TextStyle(
                color: PosPalette.of(context).muted,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 8),
            if (data.errors.isNotEmpty) ...[
              Text(
                'Some alerts are unavailable: ${data.errors.join(', ')}. Refresh to retry.',
                style: const TextStyle(
                  color: Colors.orangeAccent,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 12),
            ],
            LayoutBuilder(
              builder: (context, box) {
                const spacing = 8.0;
                final columns = box.maxWidth >= 960
                    ? 4
                    : box.maxWidth >= 620
                    ? 3
                    : box.maxWidth >= 400
                    ? 2
                    : 1;
                final tileWidth =
                    (box.maxWidth - spacing * (columns - 1)) / columns;
                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    for (final tile in tiles)
                      SizedBox(width: tileWidth, child: tile),
                  ],
                );
              },
            ),
          ],
        ),
      );
    },
  );
}

class _ActionNeededData {
  const _ActionNeededData({
    required this.lowStock,
    required this.expiringSoon,
    required this.expiryWarningDays,
    required this.unpaidCents,
    required this.supplierDueCents,
    required this.supplierOverdueCount,
    required this.supplierDueTodayCount,
    required this.expectedCashCents,
    required this.cashDrawerAvailable,
    required this.wastageUnits,
    required this.wastageKnownCostCents,
    required this.wastageUnknownCostUnits,
    required this.stockCostCents,
    required this.stockRetailCents,
    required this.voidsToday,
    required this.pendingOrders,
    required this.pendingTakeaways,
    required this.discountTodayCents,
    required this.countedCashShifts,
    required this.cashMismatchedShifts,
    required this.cashOverCents,
    required this.cashShortCents,
    required this.cashierTop,
    required this.cashierSalesAvailable,
    required this.errors,
  });
  final int expiryWarningDays;
  final bool cashDrawerAvailable;
  final List<String> errors;
  final int? lowStock,
      expiringSoon,
      unpaidCents,
      supplierDueCents,
      supplierOverdueCount,
      supplierDueTodayCount,
      expectedCashCents,
      wastageUnits,
      wastageKnownCostCents,
      wastageUnknownCostUnits,
      stockCostCents,
      stockRetailCents,
      voidsToday,
      pendingOrders,
      pendingTakeaways,
      discountTodayCents,
      countedCashShifts,
      cashMismatchedShifts,
      cashOverCents,
      cashShortCents;
  final ({String name, int netSalesCents, int orders})? cashierTop;
  final bool cashierSalesAvailable;
}

class ActionNeededTile extends StatelessWidget {
  const ActionNeededTile(
    this.icon,
    this.color,
    this.title,
    this.value, {
    super.key,
    this.onTap,
  });
  final IconData icon;
  final Color color;
  final String title, value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = PosPalette.of(context);
    final child = Container(
      height: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: palette.panel,
        border: Border.all(color: palette.border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: color.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: color, size: 16),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 10.5,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, size: 18, color: palette.muted),
          ],
        ],
      ),
    );
    if (onTap == null) {
      return SizedBox(width: 218, height: 88, child: child);
    }
    return SizedBox(
      width: 218,
      height: 88,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: child,
        ),
      ),
    );
  }
}

// Retained as a fallback component for older dashboard layouts.
// ignore: unused_element
class _LowStockAlertsPanel extends StatefulWidget {
  const _LowStockAlertsPanel();

  @override
  State<_LowStockAlertsPanel> createState() => _LowStockAlertsPanelState();
}

class _LowStockAlertsPanelState extends State<_LowStockAlertsPanel> {
  late Future<List<Map<String, dynamic>>> _alerts;
  late final AppAutoRefresh _refresh;

  @override
  void initState() {
    super.initState();
    _alerts = _load();
    _refresh = AppAutoRefresh(
      areas: {AppDataArea.menu, AppDataArea.orders},
      refresh: () {
        if (mounted) {
          setState(() {
            _alerts = _load();
          });
        }
      },
      canRefresh: () => mounted,
      canPoll: () => mounted,
    );
  }

  @override
  void dispose() {
    _refresh.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await Supabase.instance.client
        .from('items')
        .select('id,name,stock_quantity')
        .not('stock_quantity', 'is', null)
        .lte('stock_quantity', 5)
        .order('stock_quantity')
        .order('name');
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<List<Map<String, dynamic>>>(
    future: _alerts,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const SizedBox.shrink();
      }
      if (!snapshot.hasData || snapshot.data!.isEmpty) {
        return const SizedBox.shrink();
      }
      final alerts = snapshot.data!;
      return DashboardPanel(
        color: Colors.orangeAccent.withValues(alpha: .10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.notifications_active_outlined,
                  color: Colors.orangeAccent,
                ),
                const SizedBox(width: 10),
                Text(
                  '${alerts.length} low-stock alert${alerts.length == 1 ? '' : 's'}',
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Items at 5 or fewer units. Replenish them from Inventory & Menu.',
              style: TextStyle(
                color: PosPalette.of(context).muted,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: alerts
                  .map(
                    (item) => Chip(
                      avatar: const Icon(
                        Icons.warning_amber_rounded,
                        color: Colors.orangeAccent,
                        size: 18,
                      ),
                      label: Text(
                        '${item['name']} · ${item['stock_quantity']} left',
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
        ),
      );
    },
  );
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
                    : PosPalette.of(context).muted,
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
                      style: TextStyle(
                        color: PosPalette.of(context).muted,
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
                  backgroundColor: PosPalette.of(context).border,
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

class _MovementPanel extends StatelessWidget {
  const _MovementPanel({
    required this.title,
    required this.description,
    required this.values,
    required this.error,
  });
  final String title, description;
  final List<ProductSales> values;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final fast = values.take(5).toList(growable: false);
    final slow = values.reversed.take(5).toList(growable: false);
    return DashboardPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 5),
          Text(
            description,
            style: TextStyle(color: PosPalette.of(context).muted, fontSize: 11),
          ),
          const SizedBox(height: 16),
          if (values.isEmpty)
            Text(
              error == null
                  ? 'No menu sales found in this period.'
                  : 'Sales movement is unavailable. Apply supabase/sales_movement_analysis.sql.',
              style: TextStyle(
                color: PosPalette.of(context).muted,
                fontSize: 12,
              ),
            )
          else ...[
            const Text(
              'FAST-MOVING',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: AppTheme.posGreen,
              ),
            ),
            const SizedBox(height: 7),
            for (final row in fast)
              _MovementRow(
                value: row,
                maximum: fast.first.quantity,
                fast: true,
              ),
            const SizedBox(height: 14),
            const Text(
              'SLOW-MOVING',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Colors.orangeAccent,
              ),
            ),
            const SizedBox(height: 7),
            for (final row in slow)
              _MovementRow(
                value: row,
                maximum: fast.first.quantity,
                fast: false,
              ),
          ],
        ],
      ),
    );
  }
}

class _MovementRow extends StatelessWidget {
  const _MovementRow({
    required this.value,
    required this.maximum,
    required this.fast,
  });
  final ProductSales value;
  final int maximum;
  final bool fast;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Icon(
          fast ? Icons.trending_up_rounded : Icons.trending_down_rounded,
          size: 18,
          color: fast ? AppTheme.posGreen : Colors.orangeAccent,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              LinearProgressIndicator(
                value: maximum == 0
                    ? 0
                    : (value.quantity / maximum).clamp(0, 1),
                minHeight: 5,
                borderRadius: BorderRadius.circular(8),
                backgroundColor: PosPalette.of(context).border,
                valueColor: AlwaysStoppedAnimation(
                  fast ? AppTheme.posGreen : Colors.orangeAccent,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '${value.quantity} sold\n${money(value.amountCents)}',
          textAlign: TextAlign.end,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

class _PaymentPainter extends CustomPainter {
  _PaymentPainter(this.rows, {required this.trackColor});
  final List<ReportBreakdown> rows;
  final Color trackColor;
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
    canvas.drawArc(ring, 0, math.pi * 2, false, paint..color = trackColor);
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
  bool shouldRepaint(covariant _PaymentPainter old) =>
      old.rows != rows || old.trackColor != trackColor;
}
