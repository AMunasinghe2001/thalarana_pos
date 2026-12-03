import 'package:flutter/material.dart';
import '../../data/repositories/pending_fulfillment_store.dart';
import '../../data/repositories/pending_handover_summary.dart';
import '../../data/repositories/unpaid_bill_repository.dart';
import '../../../../core/presentation/business_time.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/pos_dialog.dart';

/// Shows a dialog listing orders that haven't been handed to the customer yet.
/// Tapping an order marks it as fulfilled (issued to customer) and removes it.
Future<void> showPendingOrdersDialog(
  BuildContext context,
  PendingFulfillmentStore store, {
  required UnpaidBillRepository unpaidBills,
  required VoidCallback onChanged,
}) => showPosDialog<void>(
  context: context,
  builder: (_) => _PendingOrdersDialog(
    store: store,
    unpaidBills: unpaidBills,
    onChanged: onChanged,
  ),
);

class _PendingOrdersDialog extends StatefulWidget {
  const _PendingOrdersDialog({
    required this.store,
    required this.unpaidBills,
    required this.onChanged,
  });
  final PendingFulfillmentStore store;
  final UnpaidBillRepository unpaidBills;
  final VoidCallback onChanged;

  @override
  State<_PendingOrdersDialog> createState() => _PendingOrdersDialogState();
}

class _PendingOrdersDialogState extends State<_PendingOrdersDialog> {
  List<PendingFulfillment>? _orders;
  List<Map<String, dynamic>> _unpaidOrders = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    await widget.store.clearOld();
    final results = await Future.wait([
      widget.store.pending(),
      widget.unpaidBills.pending(),
    ]);
    if (mounted) {
      setState(() {
        _orders = results[0] as List<PendingFulfillment>;
        _unpaidOrders = (results[1] as List<Map<String, dynamic>>)
            .where((bill) => bill['issued_at'] == null)
            .toList();
      });
    }
  }

  Future<void> _issueUnpaid(Map<String, dynamic> bill, int batchIndex) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.unpaidBills.markIssued(
        bill['id'] as String,
        (bill['revision'] as num).toInt(),
        bill['pending_batches'] as List,
        batchIndex,
      );
      widget.onChanged();
      await _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
        await _reload();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fulfill(PendingFulfillment order) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.store.markFulfilled(
        order.orderNumber,
        batchId: order.batchId,
      );
      widget.onChanged();
      await _reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _pendingChangeLabel(Map change) {
    final modifiers = (change['modifiers'] as List? ?? const [])
        .map((raw) => (raw as Map)['name'] as String?)
        .whereType<String>()
        .where((name) => name.isNotEmpty)
        .join(', ');
    final action = change['kind'] == 'remove' ? 'Cancel' : 'Prepare';
    final item = '${change['name']} x${change['quantity']}';
    return modifiers.isEmpty ? '$action $item' : '$action $item ($modifiers)';
  }

  Widget _orderCard({
    required String number,
    required bool paid,
    required bool isUpdate,
    required String orderType,
    required DateTime orderedAt,
    required DateTime batchAt,
    required List<String> items,
    required VoidCallback onIssued,
  }) {
    final palette = PosPalette.of(context);
    final color = paid
        ? (palette.dark ? const Color(0xFF35D39A) : const Color(0xFF087A52))
        : (palette.dark ? const Color(0xFFFFBA55) : const Color(0xFFA65200));
    final compact = MediaQuery.sizeOf(context).width < 390;
    return PosDialogTile(
      key: ValueKey(
        'pending-${paid ? 'paid' : 'unpaid'}-$number-${batchAt.toIso8601String()}',
      ),
      accent: color,
      child: Padding(
        padding: EdgeInsets.all(compact ? 10 : 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  constraints: const BoxConstraints(minWidth: 44, maxWidth: 68),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: palette.dark ? .18 : .12),
                    border: Border.all(color: color.withValues(alpha: .38)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    number,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: color,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Order $number',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: palette.dark ? .2 : .13),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: color.withValues(alpha: .48)),
                  ),
                  child: Text(
                    paid ? 'PAID' : 'UNPAID',
                    style: TextStyle(
                      color: color,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: .4,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${orderType.toUpperCase()} \u00B7 Ordered ${sriLankaDateTime(orderedAt)}',
              style: TextStyle(fontSize: 11, color: palette.muted),
            ),
            const SizedBox(height: 3),
            Text(
              '${isUpdate ? 'UPDATE' : 'ORIGINAL'} \u00B7 ${sriLankaDateTime(batchAt)}',
              style: TextStyle(fontSize: 11, color: color),
            ),
            if (items.isNotEmpty) ...[
              const SizedBox(height: 7),
              for (final item in items)
                Text(item, style: Theme.of(context).textTheme.bodySmall),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _busy ? null : onIssued,
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  minimumSize: const Size(88, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                ),
                icon: const Icon(Icons.check_rounded, size: 16),
                label: const Text('Issued'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final orders = _orders;
    final pendingCounts = pendingHandoverCounts(
      orders ?? const <PendingFulfillment>[],
      _unpaidOrders,
    );
    final entries =
        <
            ({
              DateTime date,
              PendingFulfillment? order,
              Map<String, dynamic>? bill,
              int? batchIndex,
            })
          >[
            for (final order in orders ?? <PendingFulfillment>[])
              (
                date: order.createdAt,
                order: order,
                bill: null,
                batchIndex: null,
              ),
            for (final bill in _unpaidOrders)
              for (
                var index = 0;
                index < (bill['pending_batches'] as List).length;
                index++
              )
                if ((bill['pending_batches'] as List)[index]['issued_at'] ==
                    null)
                  (
                    date: DateTime.parse(
                      (bill['pending_batches'] as List)[index]['at'] as String,
                    ),
                    order: null,
                    bill: bill,
                    batchIndex: index,
                  ),
          ]
          ..sort((a, b) => b.date.compareTo(a.date));
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      title: PosDialogHeader(
        icon: Icons.pending_actions,
        title: 'Pending Orders',
        subtitle: orders == null
            ? 'Loading handovers'
            : '${pendingCounts.total} handovers waiting',
        accent: const Color(0xFF6477D2),
        onClose: () => Navigator.pop(context),
      ),
      content: SizedBox(
        key: const Key('pending-orders-list'),
        width: 520,
        height: orders != null && entries.isEmpty
            ? 132
            : posDialogListHeight(
                context,
                rowCount: entries.length,
                estimatedRowHeight: MediaQuery.sizeOf(context).width < 390
                    ? 240
                    : 170,
                maxHeight: 380,
              ),
        child: orders == null
            ? const Center(child: CircularProgressIndicator())
            : entries.isEmpty
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      size: 48,
                      color: PosPalette.of(context).accent,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'All orders have been issued!',
                      style: TextStyle(fontSize: 16),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'No pending orders to hand over.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              )
            : ListView.separated(
                itemCount: entries.length,
                separatorBuilder: (_, _) => const SizedBox(height: 4),
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  if (entry.bill case final bill?) {
                    final orderNumber = (bill['order_number'] as num).toInt();
                    final batch =
                        (bill['pending_batches'] as List)[entry.batchIndex!]
                            as Map;
                    return _orderCard(
                      number: '#$orderNumber',
                      paid: false,
                      isUpdate: batch['source'] == 'update',
                      orderType: bill['order_type'] as String,
                      orderedAt: DateTime.parse(bill['created_at'] as String),
                      batchAt: DateTime.parse(batch['at'] as String),
                      items: [
                        for (final raw in batch['changes'] as List)
                          _pendingChangeLabel(raw as Map),
                      ],
                      onIssued: () => _issueUnpaid(bill, entry.batchIndex!),
                    );
                  }
                  final order = entry.order!;
                  return _orderCard(
                    number: order.displayNumber,
                    paid: true,
                    isUpdate: order.isUpdate,
                    orderType: order.orderType,
                    orderedAt: order.createdAt,
                    batchAt: order.createdAt,
                    items: order.itemSummary,
                    onIssued: () => _fulfill(order),
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
