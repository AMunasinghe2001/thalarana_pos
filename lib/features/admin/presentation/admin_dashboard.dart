import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/data/app_data_sync.dart';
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
    this.itemMovement = const [],
    this.categoryMovement = const [],
    this.salesMovementError,
  });
  final BusinessReport report;
  final bool monthly, hourly;
  final List<ProductSales> topProducts;
  final String? topProductsError;
  final List<ProductSales> itemMovement, categoryMovement;
  final String? salesMovementError;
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
          const _ActionNeededPanel(),
          const SizedBox(height: 18),
          DashboardPanel(
            child: BusinessTrendChart(
              points: report.trend,
              monthly: monthly,
              hourly: hourly,
            ),
          ),
          const SizedBox(height: 18),
          _salesMovement(),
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

class _ActionNeededPanel extends StatefulWidget {
  const _ActionNeededPanel();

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
        if (mounted) setState(() => _data = _load());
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
    final today = BusinessDate.today();
    final expiryEnd = today.add(const Duration(days: 30));
    final values = await Future.wait([
      _safe(() async {
        final rows = await client
            .from('items')
            .select('id')
            .not('stock_quantity', 'is', null)
            .lte('stock_quantity', 5);
        return rows.length;
      }, 0),
      _safe(() async {
        final rows = await client
            .from('goods_received_note_lines')
            .select('id')
            .not('expiry_date', 'is', null)
            .gte('expiry_date', BusinessDate.iso(today))
            .lte('expiry_date', BusinessDate.iso(expiryEnd));
        return rows.length;
      }, 0),
      _safe(() async {
        final rows = await client.from('unpaid_bills').select('total_amount');
        return rows.fold<int>(
          0,
          (sum, row) =>
              sum +
              (((row['total_amount'] as num?)?.toDouble() ?? 0) * 100).round(),
        );
      }, 0),
      _safe(() async {
        final cutoff = today.subtract(const Duration(days: 2));
        final rows = await client
            .from('supplier_purchases')
            .select('total_amount,payments:supplier_payments(amount)')
            .lte('purchase_date', BusinessDate.iso(cutoff));
        return rows.fold<int>(0, (sum, row) {
          final paid = (row['payments'] as List? ?? const []).fold<double>(
            0,
            (total, payment) =>
                total + ((payment as Map)['amount'] as num).toDouble(),
          );
          final due = ((row['total_amount'] as num).toDouble() - paid).clamp(
            0,
            double.infinity,
          );
          return sum + (due * 100).round();
        });
      }, 0),
      _safe(() async {
        final row = await client.rpc('get_current_cashier_shift');
        if (row == null) return -1;
        return (row as Map)['expected_cash_cents'] as int? ?? 0;
      }, -1),
      _safe(() async {
        final rows = await client
            .from('stock_adjustments')
            .select('quantity')
            .gte(
              'created_at',
              BusinessDate.iso(DateTime.utc(today.year, today.month)),
            )
            .inFilter('reason', ['damaged', 'expired', 'lost', 'other']);
        return rows.fold<int>(
          0,
          (sum, row) => sum + ((row['quantity'] as num?)?.toInt() ?? 0),
        );
      }, 0),
      _safe(() async {
        final rows = await client.rpc('get_stock_valuation_report');
        return (rows as List).fold<int>(
          0,
          (sum, row) =>
              sum +
              ((((row as Map)['cost_value'] as num?)?.toDouble() ?? 0) * 100)
                  .round(),
        );
      }, 0),
      _safe(() async {
        final rows = await client.rpc('get_stock_valuation_report');
        return (rows as List).fold<int>(
          0,
          (sum, row) =>
              sum +
              ((((row as Map)['retail_value'] as num?)?.toDouble() ?? 0) * 100)
                  .round(),
        );
      }, 0),
      _safe(() async {
        final start = BusinessDate.iso(today);
        final rows = await client
            .from('order_voids')
            .select('id')
            .gte('voided_at', '$start 00:00:00+05:30');
        return rows.length;
      }, 0),
      _safe(() async {
        final rows = await client
            .from('unpaid_bills')
            .select('id,order_type')
            .isFilter('issued_at', null);
        return rows.length;
      }, 0),
      _safe(() async {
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
      }, 0),
      _safe(() async {
        final rows = await client
            .from('unpaid_bills')
            .select('id,order_type')
            .isFilter('issued_at', null)
            .eq('order_type', 'takeaway');
        return rows.length;
      }, 0),
    ]);
    return _ActionNeededData(
      lowStock: values[0],
      expiringSoon: values[1],
      unpaidCents: values[2],
      supplierDueCents: values[3],
      expectedCashCents: values[4],
      wastageUnits: values[5],
      stockCostCents: values[6],
      stockRetailCents: values[7],
      voidsToday: values[8],
      pendingOrders: values[9],
      discountTodayCents: values[10],
      pendingTakeaways: values[11],
    );
  }

  Future<T> _safe<T>(Future<T> Function() action, T fallback) async {
    try {
      return await action();
    } catch (_) {
      return fallback;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_ActionNeededData>(
    future: _data,
    builder: (context, snapshot) {
      if (!snapshot.hasData) return const SizedBox.shrink();
      final data = snapshot.data!;
      final tiles = [
        _ActionTile(
          Icons.warning_amber_rounded,
          Colors.orangeAccent,
          'Low stock',
          '${data.lowStock} item${data.lowStock == 1 ? '' : 's'} need replenishing',
        ),
        _ActionTile(
          Icons.event_busy_outlined,
          Colors.amberAccent,
          'Expiry within 30 days',
          '${data.expiringSoon} batch${data.expiringSoon == 1 ? '' : 'es'} need checking',
        ),
        _ActionTile(
          Icons.delete_sweep_outlined,
          Colors.deepOrangeAccent,
          'Monthly wastage',
          '${data.wastageUnits} damaged, expired or lost units',
        ),
        _ActionTile(
          Icons.inventory_2_outlined,
          Colors.lightBlueAccent,
          'Stock valuation',
          'Cost ${money(data.stockCostCents)} · Retail ${money(data.stockRetailCents)}',
        ),
        _ActionTile(
          Icons.receipt_long_outlined,
          Colors.lightBlueAccent,
          'Unpaid bills',
          data.unpaidCents == 0 ? 'No unpaid balance' : money(data.unpaidCents),
        ),
        _ActionTile(
          Icons.storefront_outlined,
          AppTheme.posGreen,
          'Supplier dues',
          data.supplierDueCents == 0
              ? 'No overdue supplier dues'
              : money(data.supplierDueCents),
        ),
        _ActionTile(
          Icons.point_of_sale_outlined,
          AppTheme.posGreen,
          'Cash drawer',
          data.expectedCashCents < 0
              ? 'No shift is open'
              : 'Expected ${money(data.expectedCashCents)}',
        ),
        _ActionTile(
          Icons.block_outlined,
          Colors.orangeAccent,
          'Voids / discounts today',
          '${data.voidsToday} voided · ${money(data.discountTodayCents)} discounts',
        ),
        _ActionTile(
          Icons.restaurant_outlined,
          Colors.purpleAccent,
          'Pending kitchen orders',
          '${data.pendingOrders} pending · ${data.pendingTakeaways} takeaway',
        ),
      ];
      return DashboardPanel(
        color: const Color(0xFF173127),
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
            const SizedBox(height: 5),
            const Text(
              'Stock, expiry, dues and cash items that need attention.',
              style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: tiles
                  .map((tile) => SizedBox(width: 235, child: tile))
                  .toList(),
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
    required this.unpaidCents,
    required this.supplierDueCents,
    required this.expectedCashCents,
    required this.wastageUnits,
    required this.stockCostCents,
    required this.stockRetailCents,
    required this.voidsToday,
    required this.pendingOrders,
    required this.pendingTakeaways,
    required this.discountTodayCents,
  });
  final int lowStock,
      expiringSoon,
      unpaidCents,
      supplierDueCents,
      expectedCashCents,
      wastageUnits,
      stockCostCents,
      stockRetailCents,
      voidsToday,
      pendingOrders,
      pendingTakeaways,
      discountTodayCents;
}

class _ActionTile extends StatelessWidget {
  const _ActionTile(this.icon, this.color, this.title, this.value);
  final IconData icon;
  final Color color;
  final String title, value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        Icon(icon, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFB8C4BB), fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    ),
  );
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
            const Text(
              'Items at 5 or fewer units. Replenish them from Inventory & Menu.',
              style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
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

// ignore: unused_element
class _SupplierPaymentReminderPanel extends StatelessWidget {
  const _SupplierPaymentReminderPanel();

  Future<List<Map<String, dynamic>>> _load() async {
    final cutoff = DateTime.now().subtract(const Duration(days: 2));
    final rows = await Supabase.instance.client
        .from('supplier_purchases')
        .select(
          'purchase_number,purchase_date,total_amount,supplier:suppliers(name),payments:supplier_payments(amount)',
        )
        .lte(
          'purchase_date',
          '${cutoff.year}-${cutoff.month.toString().padLeft(2, '0')}-${cutoff.day.toString().padLeft(2, '0')}',
        )
        .order('purchase_date');
    return rows
        .map((row) {
          final result = Map<String, dynamic>.from(row);
          final paid = (row['payments'] as List? ?? const []).fold<double>(
            0,
            (sum, payment) =>
                sum + ((payment as Map)['amount'] as num).toDouble(),
          );
          result['outstanding'] =
              (row['total_amount'] as num).toDouble() - paid;
          return result;
        })
        .where((row) {
          return (row['outstanding'] as double) > 0.004;
        })
        .toList();
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<List<Map<String, dynamic>>>(
    future: _load(),
    builder: (context, snapshot) {
      if (!snapshot.hasData || snapshot.data!.isEmpty) {
        return const SizedBox.shrink();
      }
      final invoices = snapshot.data!;
      return DashboardPanel(
        color: Colors.lightBlueAccent.withValues(alpha: .08),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${invoices.length} supplier payment reminder${invoices.length == 1 ? '' : 's'}',
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Outstanding supplier invoices received 3 or more days ago.',
              style: TextStyle(color: Color(0xFF99A69B), fontSize: 12),
            ),
            const SizedBox(height: 10),
            for (final invoice in invoices.take(6))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  '${((invoice['supplier'] as Map?)?['name']) ?? 'Supplier'} · Purchase #${invoice['purchase_number']} · ${invoice['purchase_date']}',
                ),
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
            style: const TextStyle(color: Color(0xFF99A69B), fontSize: 11),
          ),
          const SizedBox(height: 16),
          if (values.isEmpty)
            Text(
              error == null
                  ? 'No menu sales found in this period.'
                  : 'Sales movement is unavailable. Apply supabase/sales_movement_analysis.sql.',
              style: const TextStyle(color: Color(0xFF99A69B), fontSize: 12),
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
                backgroundColor: Colors.white.withValues(alpha: .06),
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
