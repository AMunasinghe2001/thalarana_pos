import 'package:flutter/material.dart';
import '../../data/repositories/pending_fulfillment_store.dart';
import '../../data/repositories/unpaid_bill_repository.dart';
import '../../../../core/presentation/business_time.dart';

const _green = Color(0xFF26C778);

/// Shows a dialog listing orders that haven't been handed to the customer yet.
/// Tapping an order marks it as fulfilled (issued to customer) and removes it.
Future<void> showPendingOrdersDialog(
  BuildContext context,
  PendingFulfillmentStore store, {
  required UnpaidBillRepository unpaidBills,
  required VoidCallback onChanged,
}) => showDialog<void>(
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

  Future<void> _issueUnpaid(Map<String, dynamic> bill) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.unpaidBills.markIssued(
        bill['id'] as String,
        (bill['revision'] as num).toInt(),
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
      await widget.store.markFulfilled(order.orderNumber);
      widget.onChanged();
      await _reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _money(int cents) => 'Rs. ${(cents / 100).toStringAsFixed(2)}';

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

  @override
  Widget build(BuildContext context) {
    final orders = _orders;
    final entries =
        <
            ({
              DateTime date,
              PendingFulfillment? order,
              Map<String, dynamic>? bill,
            })
          >[
            for (final order in orders ?? <PendingFulfillment>[])
              (date: order.createdAt, order: order, bill: null),
            for (final bill in _unpaidOrders)
              (
                date: DateTime.parse(
                  ((bill['revision'] as num?)?.toInt() ?? 0) > 0
                      ? bill['updated_at'] as String
                      : bill['created_at'] as String,
                ),
                order: null,
                bill: bill,
              ),
          ]
          ..sort((a, b) => b.date.compareTo(a.date));
    return AlertDialog(
      backgroundColor: const Color(0xFF1E2722),
      title: Row(
        children: [
          const Icon(Icons.pending_actions, color: _green),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Pending Orders',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          if (orders != null && (orders.isNotEmpty || _unpaidOrders.isNotEmpty))
            CircleAvatar(
              radius: 14,
              backgroundColor: Colors.orangeAccent,
              child: Text(
                '${orders.length + _unpaidOrders.length}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: Colors.black,
                ),
              ),
            ),
        ],
      ),
      content: SizedBox(
        width: 520,
        height: 420,
        child: orders == null
            ? const Center(child: CircularProgressIndicator())
            : orders.isEmpty && _unpaidOrders.isEmpty
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check_circle_outline, size: 48, color: _green),
                    SizedBox(height: 12),
                    Text(
                      'All orders have been issued!',
                      style: TextStyle(fontSize: 16),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'No pending orders to hand over.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              )
            : ListView.separated(
                itemCount: entries.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  if (entry.bill case final bill?) {
                    final orderNumber = (bill['order_number'] as num).toInt();
                    final batches =
                        bill['pending_batches'] as List? ?? const [];
                    final total = (bill['total_amount'] as num).toDouble();
                    return ListTile(
                      title: Text(
                        'Order #$orderNumber · Unpaid · Rs. ${total.toStringAsFixed(2)}',
                        style: const TextStyle(color: Colors.white),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${sriLankaDateTime(DateTime.parse(bill['created_at'] as String))} · ${(bill['order_type'] as String).toUpperCase()}',
                            style: const TextStyle(color: Colors.white70),
                          ),
                          for (
                            var batchIndex = 0;
                            batchIndex < batches.length;
                            batchIndex++
                          ) ...[
                            const SizedBox(height: 5),
                            Text(
                              '${(batches[batchIndex] as Map)['source'] == 'original' ? 'Original' : 'Update'} · ${sriLankaDateTime(DateTime.parse((batches[batchIndex] as Map)['at'] as String))}',
                              style: const TextStyle(
                                color: Colors.orangeAccent,
                                fontSize: 11,
                              ),
                            ),
                            for (final raw
                                in (batches[batchIndex] as Map)['changes']
                                    as List)
                              Text(
                                _pendingChangeLabel(raw as Map),
                                style: const TextStyle(color: Colors.white70),
                              ),
                          ],
                        ],
                      ),
                      trailing: FilledButton(
                        onPressed: _busy ? null : () => _issueUnpaid(bill),
                        child: const Text('Issued'),
                      ),
                    );
                  }
                  final order = entry.order!;
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: _green.withValues(alpha: .15),
                      child: Text(
                        order.displayNumber.replaceFirst('#', ''),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: _green,
                        ),
                      ),
                    ),
                    title: Text(
                      'Order ${order.displayNumber}  ·  ${_money(order.totalCents)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: Colors.white,
                      ),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        Text(
                          '${order.orderType.toUpperCase()}  ·  ${sriLankaDateTime(order.createdAt)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.orangeAccent,
                          ),
                        ),
                        if (order.itemSummary.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              order.itemSummary.join(', '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.grey,
                              ),
                            ),
                          ),
                      ],
                    ),
                    trailing: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: _green,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onPressed: _busy ? null : () => _fulfill(order),
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text(
                        'Issued',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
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
