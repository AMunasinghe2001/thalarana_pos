import 'package:flutter/material.dart';

import '../../../../core/widgets/pos_dialog.dart';
import '../../data/models/menu_models.dart';

class LowStockAlertsDialog extends StatelessWidget {
  const LowStockAlertsDialog({super.key, required this.items});

  final List<MenuItem> items;

  @override
  Widget build(BuildContext context) {
    final alerts = items
        .where((item) => item.isLowStock || item.isSoldOut)
        .toList();
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      title: PosDialogHeader(
        icon: Icons.warning_amber_rounded,
        title: 'Low stock alerts',
        subtitle: '${alerts.length} items need attention',
        accent: const Color(0xFFBF7715),
        onClose: () => Navigator.pop(context),
      ),
      content: SizedBox(
        key: const Key('low-stock-list'),
        width: 430,
        height: posDialogListHeight(
          context,
          rowCount: alerts.length,
          estimatedRowHeight: 100,
          maxHeight: 340,
        ),
        child: alerts.isEmpty
            ? const Center(child: Text('No low-stock items.'))
            : ListView(
                children: [
                  for (final item in alerts)
                    PosDialogTile(
                      child: ListTile(
                        leading: const Icon(
                          Icons.warning_amber_rounded,
                          color: Colors.orangeAccent,
                        ),
                        title: Text(item.name),
                        subtitle: Text(
                          item.isSoldOut ? 'Sold out' : 'Low stock',
                        ),
                        trailing: Text(
                          '${item.stockQuantity ?? 0} left',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                ],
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
