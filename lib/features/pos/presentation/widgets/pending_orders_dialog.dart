import 'package:flutter/material.dart';
import '../../data/repositories/pending_fulfillment_store.dart';

const _green = Color(0xFF26C778);

/// Shows a dialog listing orders that haven't been handed to the customer yet.
/// Tapping an order marks it as fulfilled (issued to customer) and removes it.
Future<void> showPendingOrdersDialog(
  BuildContext context,
  PendingFulfillmentStore store, {
  required VoidCallback onChanged,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _PendingOrdersDialog(store: store, onChanged: onChanged),
    );

class _PendingOrdersDialog extends StatefulWidget {
  const _PendingOrdersDialog({
    required this.store,
    required this.onChanged,
  });
  final PendingFulfillmentStore store;
  final VoidCallback onChanged;

  @override
  State<_PendingOrdersDialog> createState() => _PendingOrdersDialogState();
}

class _PendingOrdersDialogState extends State<_PendingOrdersDialog> {
  List<PendingFulfillment>? _orders;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final orders = await widget.store.pending();
    if (mounted) setState(() => _orders = orders);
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

  String _timeAgo(DateTime utc) {
    final diff = DateTime.now().toUtc().difference(utc);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final orders = _orders;
    return AlertDialog(
      backgroundColor: const Color(0xFF1E2722),
      title: Row(
        children: [
          const Icon(Icons.pending_actions, color: _green),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Pending Orders',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          if (orders != null && orders.isNotEmpty)
            CircleAvatar(
              radius: 14,
              backgroundColor: Colors.orangeAccent,
              child: Text(
                '${orders.length}',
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
            : orders.isEmpty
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
                itemCount: orders.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final order = orders[index];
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
                      ),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        Text(
                          '${order.orderType.toUpperCase()}  ·  ${_timeAgo(order.createdAt)}',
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
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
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
