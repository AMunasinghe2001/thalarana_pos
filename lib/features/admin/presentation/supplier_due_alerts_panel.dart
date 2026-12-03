import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/data/app_data_sync.dart';
import '../../../core/theme/app_theme.dart';
import '../../accounts/data/business_report.dart';
import '../data/admin_profile_repository.dart';

/// Standard credit window (in days) after receiving goods from a supplier.
const int kSupplierPaymentCreditDays = 3;

/// Payment reminder item for an unpaid supplier purchase invoice.
class SupplierDueAlert {
  const SupplierDueAlert({
    required this.purchaseId,
    required this.purchaseNumber,
    required this.supplierId,
    required this.supplierName,
    required this.supplierInvoice,
    required this.purchaseDate,
    required this.dueDate,
    required this.daysRemaining,
    required this.totalCents,
    this.paidCents = 0,
    this.adjustmentCents = 0,
    required this.outstandingCents,
  });

  final String purchaseId;
  final int purchaseNumber;
  final String supplierId;
  final String supplierName;
  final String supplierInvoice;
  final DateTime purchaseDate;
  final DateTime dueDate;

  /// `dueDate - today` in days. Negative = overdue, 0 = due today, positive = days left.
  final int daysRemaining;
  final int totalCents;
  final int paidCents;
  final int adjustmentCents;
  final int outstandingCents;
  bool get isSettled => outstandingCents <= 0;

  bool get isOverdue => daysRemaining < 0;
  bool get isDueToday => daysRemaining == 0;
  bool get isUrgent => daysRemaining <= 0;

  String get dueStatusLabel {
    if (isSettled) {
      return paidCents >= totalCents ? 'Paid' : 'Settled by payment / credit';
    }
    if (daysRemaining < 0) {
      final overdueDays = -daysRemaining;
      return 'Overdue by $overdueDays ${overdueDays == 1 ? 'day' : 'days'}';
    }
    if (daysRemaining == 0) {
      return 'Due today';
    }
    return '$daysRemaining ${daysRemaining == 1 ? 'day' : 'days'} left';
  }
}

/// Aggregated supplier due state for the Admin Dashboard.
class SupplierDueSummary {
  const SupplierDueSummary(this.alerts);

  static const empty = SupplierDueSummary([]);

  final List<SupplierDueAlert> alerts;

  int get totalDueCents =>
      alerts.fold(0, (sum, alert) => sum + alert.outstandingCents);

  int get overdueCents => alerts
      .where((alert) => alert.isOverdue)
      .fold(0, (sum, alert) => sum + alert.outstandingCents);

  int get dueTodayCents => alerts
      .where((alert) => alert.isDueToday)
      .fold(0, (sum, alert) => sum + alert.outstandingCents);

  int get upcomingCents => alerts
      .where((alert) => !alert.isUrgent)
      .fold(0, (sum, alert) => sum + alert.outstandingCents);

  int get overdueCount => alerts.where((alert) => alert.isOverdue).length;
  int get dueTodayCount => alerts.where((alert) => alert.isDueToday).length;
  int get upcomingCount => alerts.where((alert) => !alert.isUrgent).length;
  int get urgentCount => overdueCount + dueTodayCount;
  int get urgentCents => overdueCents + dueTodayCents;
}

int _toCents(Object? value) {
  if (value == null) return 0;
  if (value is int) return (value * 100);
  if (value is num) return (value.toDouble() * 100).round();
  final parsed = double.tryParse(value.toString());
  return parsed == null ? 0 : (parsed * 100).round();
}

/// Computes sorted supplier payment alerts using configurable credit days from purchase date.
List<SupplierDueAlert> computeSupplierDueAlerts({
  required List<Map<String, dynamic>> purchases,
  List<Map<String, dynamic>> directReturns = const [],
  List<Map<String, dynamic>> appliedCredits = const [],
  DateTime? today,
  int creditDays = kSupplierPaymentCreditDays,
  bool includeSettled = false,
}) {
  final anchor = BusinessDate.date(today ?? BusinessDate.today());

  final returnedByPurchase = <String, int>{};
  for (final ret in directReturns) {
    final purchaseId = ret['purchase_id']?.toString();
    if (purchaseId == null || purchaseId.isEmpty) continue;
    returnedByPurchase[purchaseId] =
        (returnedByPurchase[purchaseId] ?? 0) + _toCents(ret['total_amount']);
  }

  final creditByPurchase = <String, int>{};
  for (final credit in appliedCredits) {
    final purchaseId = credit['purchase_id']?.toString();
    if (purchaseId == null || purchaseId.isEmpty) continue;
    creditByPurchase[purchaseId] =
        (creditByPurchase[purchaseId] ?? 0) + _toCents(credit['amount']);
  }

  final alerts = <SupplierDueAlert>[];
  for (final row in purchases) {
    final purchaseId = row['id']?.toString() ?? '';
    final parsedDate = DateTime.tryParse(
      row['purchase_date']?.toString() ?? '',
    );
    if (parsedDate == null) continue;

    final totalCents = _toCents(row['total_amount']);
    final paidCents = (row['payments'] as List? ?? const []).fold<int>(
      0,
      (sum, payment) => sum + _toCents((payment as Map?)?['amount']),
    );
    final returnedCents = returnedByPurchase[purchaseId] ?? 0;
    final appliedCents = creditByPurchase[purchaseId] ?? 0;
    final outstandingCents =
        totalCents - paidCents - returnedCents - appliedCents;
    if (outstandingCents <= 0 && !includeSettled) continue;

    final purchaseDate = BusinessDate.date(parsedDate);
    final dueDate = purchaseDate.add(Duration(days: creditDays));
    final daysRemaining = dueDate.difference(anchor).inDays;

    final supplierMap = row['supplier'] as Map?;
    final supplierName =
        supplierMap?['name']?.toString().trim().isNotEmpty == true
        ? supplierMap!['name'].toString().trim()
        : 'Supplier';

    alerts.add(
      SupplierDueAlert(
        purchaseId: purchaseId,
        purchaseNumber: (row['purchase_number'] as num?)?.toInt() ?? 0,
        supplierId: row['supplier_id']?.toString() ?? '',
        supplierName: supplierName,
        supplierInvoice: row['supplier_invoice']?.toString().trim() ?? '',
        purchaseDate: purchaseDate,
        dueDate: dueDate,
        daysRemaining: daysRemaining,
        totalCents: totalCents,
        paidCents: paidCents,
        adjustmentCents: returnedCents + appliedCents,
        outstandingCents: outstandingCents < 0 ? 0 : outstandingCents,
      ),
    );
  }

  alerts.sort((a, b) {
    final byUrgency = a.daysRemaining.compareTo(b.daysRemaining);
    if (byUrgency != 0) return byUrgency;
    final byAmount = b.outstandingCents.compareTo(a.outstandingCents);
    if (byAmount != 0) return byAmount;
    return b.purchaseNumber.compareTo(a.purchaseNumber);
  });
  return alerts;
}

/// Fetches live unpaid supplier purchases and computes payment due alerts.
Future<SupplierDueSummary> fetchSupplierDueSummary({
  SupabaseClient? client,
  DateTime? today,
  int creditDays = kSupplierPaymentCreditDays,
}) async {
  final db = client ?? Supabase.instance.client;
  final purchasesFuture = db
      .from('supplier_purchases')
      .select(
        'id,purchase_number,supplier_id,supplier_invoice,purchase_date,total_amount,supplier:suppliers(name),payments:supplier_payments(amount)',
      )
      .order('purchase_date');

  final returnsFuture = _safeQuery(
    () => db
        .from('supplier_returns')
        .select('purchase_id,total_amount')
        .not('purchase_id', 'is', null),
  );

  final creditsFuture = _safeQuery(
    () => db
        .from('supplier_return_credit_applications')
        .select('purchase_id,amount'),
  );

  final results = await Future.wait([
    purchasesFuture,
    returnsFuture,
    creditsFuture,
  ]);

  final purchases = results[0]
      .map((row) => Map<String, dynamic>.from(row as Map))
      .toList(growable: false);
  final returns = results[1]
      .map((row) => Map<String, dynamic>.from(row as Map))
      .toList(growable: false);
  final credits = results[2]
      .map((row) => Map<String, dynamic>.from(row as Map))
      .toList(growable: false);

  return SupplierDueSummary(
    computeSupplierDueAlerts(
      purchases: purchases,
      directReturns: returns,
      appliedCredits: credits,
      today: today,
      creditDays: creditDays,
    ),
  );
}

Future<List<dynamic>> _safeQuery(
  Future<List<dynamic>> Function() action,
) async {
  try {
    return await action();
  } catch (_) {
    return const [];
  }
}

/// Prominent Admin Dashboard alert card displaying 3-day supplier payment reminders.
class SupplierDueAlertsPanel extends StatefulWidget {
  const SupplierDueAlertsPanel({
    super.key,
    this.initialSummary,
    this.loader,
    this.onOpenSupplier,
    this.margin = EdgeInsets.zero,
  });

  final SupplierDueSummary? initialSummary;
  final Future<SupplierDueSummary> Function()? loader;
  final void Function(String supplierId, DateTime purchaseDate)? onOpenSupplier;
  final EdgeInsetsGeometry margin;

  @override
  State<SupplierDueAlertsPanel> createState() => _SupplierDueAlertsPanelState();
}

class _SupplierDueAlertsPanelState extends State<SupplierDueAlertsPanel> {
  static const int _collapsedLimit = 6;
  late Future<SupplierDueSummary> _future;
  AppAutoRefresh? _refresh;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
    if (widget.initialSummary == null) {
      _refresh = AppAutoRefresh(
        areas: {AppDataArea.suppliers, AppDataArea.accounts},
        refresh: () {
          if (mounted) {
            setState(() {
              _future = _load();
            });
          }
        },
        canRefresh: () => mounted,
        canPoll: () => mounted,
      );
    }
  }

  @override
  void didUpdateWidget(covariant SupplierDueAlertsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSummary != oldWidget.initialSummary ||
        widget.loader != oldWidget.loader) {
      _future = _load();
    }
  }

  @override
  void dispose() {
    _refresh?.dispose();
    super.dispose();
  }

  Future<SupplierDueSummary> _load() async {
    if (widget.initialSummary != null) return widget.initialSummary!;
    try {
      if (widget.loader != null) return await widget.loader!();
      final profile = await AdminProfileRepository(
        Supabase.instance.client,
      ).fetchProfile();
      return await fetchSupplierDueSummary(
        creditDays: profile.supplierCreditDays,
      );
    } catch (_) {
      return SupplierDueSummary.empty;
    }
  }

  Color _accentFor(SupplierDueAlert alert) {
    if (alert.isOverdue) return Colors.redAccent;
    if (alert.isDueToday) return Colors.orangeAccent;
    if (alert.daysRemaining == 1) return Colors.amberAccent;
    return Colors.lightBlueAccent;
  }

  IconData _iconFor(SupplierDueAlert alert) {
    if (alert.isOverdue) return Icons.error_outline_rounded;
    if (alert.isDueToday) return Icons.notification_important_outlined;
    return Icons.schedule_rounded;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<SupplierDueSummary>(
    future: _future,
    builder: (context, snapshot) {
      if (!snapshot.hasData || snapshot.data!.alerts.isEmpty) {
        return const SizedBox.shrink();
      }
      final summary = snapshot.data!;
      final alerts = summary.alerts;
      final visible = _expanded
          ? alerts
          : alerts.take(_collapsedLimit).toList(growable: false);
      final hasOverdue = summary.overdueCount > 0;
      final hasDueToday = summary.dueTodayCount > 0;
      final headerAccent = hasOverdue
          ? Colors.redAccent
          : hasDueToday
          ? Colors.orangeAccent
          : Colors.lightBlueAccent;

      return Container(
        margin: widget.margin,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: headerAccent.withValues(alpha: .07),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: headerAccent.withValues(alpha: .28)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      hasOverdue || hasDueToday
                          ? Icons.notifications_active_outlined
                          : Icons.event_note_outlined,
                      color: headerAccent,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Supplier payment reminders (${alerts.length})',
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '3-day payment rule from purchase date · Tap an invoice to open supplier & pay',
                          style: TextStyle(
                            color: PosPalette.of(context).muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (summary.overdueCount > 0)
                      _SummaryBadge(
                        color: Colors.redAccent,
                        label:
                            '${summary.overdueCount} overdue · ${money(summary.overdueCents)}',
                      ),
                    if (summary.dueTodayCount > 0)
                      _SummaryBadge(
                        color: Colors.orangeAccent,
                        label:
                            '${summary.dueTodayCount} due today · ${money(summary.dueTodayCents)}',
                      ),
                    if (summary.upcomingCount > 0)
                      _SummaryBadge(
                        color: Colors.lightBlueAccent,
                        label:
                            '${summary.upcomingCount} upcoming · ${money(summary.upcomingCents)}',
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            for (final alert in visible) ...[
              _AlertRow(
                alert: alert,
                accent: _accentFor(alert),
                icon: _iconFor(alert),
                onTap: widget.onOpenSupplier == null || alert.supplierId.isEmpty
                    ? null
                    : () => widget.onOpenSupplier!(
                        alert.supplierId,
                        alert.purchaseDate,
                      ),
              ),
              if (alert != visible.last) const SizedBox(height: 8),
            ],
            if (alerts.length > _collapsedLimit) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  icon: Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                  ),
                  label: Text(
                    _expanded
                        ? 'Show fewer'
                        : 'Show all ${alerts.length} unpaid supplier invoices',
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class _SummaryBadge extends StatelessWidget {
  const _SummaryBadge({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color.withValues(alpha: .35)),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
    ),
  );
}

class _AlertRow extends StatelessWidget {
  const _AlertRow({
    required this.alert,
    required this.accent,
    required this.icon,
    this.onTap,
  });

  final SupplierDueAlert alert;
  final Color accent;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final invoicePart = alert.supplierInvoice.isEmpty
        ? ''
        : ' · Inv ${alert.supplierInvoice}';
    final palette = PosPalette.of(context);
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: palette.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: alert.isUrgent
              ? accent.withValues(alpha: .38)
              : palette.border,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, color: accent, size: 18),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${alert.supplierName} · Purchase #${alert.purchaseNumber}$invoicePart',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Purchased ${BusinessDate.iso(alert.purchaseDate)} · Due ${BusinessDate.iso(alert.dueDate)}',
                  style: TextStyle(color: palette.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                money(alert.outstandingCents),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  color: alert.isUrgent
                      ? accent
                      : Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: .16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  alert.dueStatusLabel,
                  style: TextStyle(
                    color: accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (onTap != null) ...[
            const SizedBox(width: 8),
            Icon(Icons.chevron_right, size: 18, color: palette.muted),
          ],
        ],
      ),
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: content,
      ),
    );
  }
}
