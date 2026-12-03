import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/data/paged_fetch.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../../accounts/data/business_report.dart';

Future<void> showExpiryAlertsDialog(
  BuildContext context,
  SupabaseClient client, {
  required int days,
}) => showPosDialog<void>(
  context: context,
  builder: (_) => _ExpiryAlertsDialog(client: client, days: days),
);

class _ExpiryAlertsDialog extends StatefulWidget {
  const _ExpiryAlertsDialog({required this.client, required this.days});
  final SupabaseClient client;
  final int days;

  @override
  State<_ExpiryAlertsDialog> createState() => _ExpiryAlertsDialogState();
}

class _ExpiryAlertsDialogState extends State<_ExpiryAlertsDialog> {
  late Future<List<({String item, String batch, String expiry, int quantity})>>
  _future = _load();

  Future<List<({String item, String batch, String expiry, int quantity})>>
  _load() async {
    final today = BusinessDate.today();
    final end = today.add(Duration(days: widget.days));
    final lines = await fetchAllPages((from, to) async {
      final page = await widget.client
          .from('goods_received_note_lines')
          .select(
            'id,purchase_item_id,expiry_date,batch_number,purchase_item:supplier_purchase_items(description)',
          )
          .gte('expiry_date', BusinessDate.iso(today))
          .lte('expiry_date', BusinessDate.iso(end))
          .order('expiry_date')
          .order('id')
          .range(from, to);
      return page.map((row) => Map<String, dynamic>.from(row)).toList();
    });
    final batches = await fetchAllPages((from, to) async {
      final page = await widget.client
          .from('item_stock_price_batches')
          .select('id,supplier_purchase_item_id,remaining_quantity')
          .not('supplier_purchase_item_id', 'is', null)
          .gt('remaining_quantity', 0)
          .order('id')
          .range(from, to);
      return page.map((row) => Map<String, dynamic>.from(row)).toList();
    });
    final remainingByPurchase = <String, int>{};
    for (final batch in batches) {
      final id = batch['supplier_purchase_item_id'] as String?;
      if (id == null) continue;
      remainingByPurchase.update(
        id,
        (value) => value + (batch['remaining_quantity'] as num).toInt(),
        ifAbsent: () => (batch['remaining_quantity'] as num).toInt(),
      );
    }
    return [
      for (final line in lines)
        if ((remainingByPurchase[line['purchase_item_id']] ?? 0) > 0)
          (
            item:
                (line['purchase_item'] as Map?)?['description'] as String? ??
                'Tracked item',
            batch: line['batch_number'] as String? ?? '-',
            expiry: line['expiry_date'] as String,
            quantity: remainingByPurchase[line['purchase_item_id']]!,
          ),
    ];
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context),
    child: AlertDialog(
      title: PosDialogHeader(
        icon: Icons.event_busy_outlined,
        title: 'Expiry within ${widget.days} days',
        subtitle: 'Active batches with stock remaining',
        accent: const Color(0xFFBF7715),
        onClose: () => Navigator.pop(context),
      ),
      content: SizedBox(
        width: 620,
        height: (MediaQuery.sizeOf(context).height * .55).clamp(180.0, 420.0),
        child: FutureBuilder(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Text('Could not load expiry batches: ${snapshot.error}'),
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final rows = snapshot.data!;
            if (rows.isEmpty) {
              return const Center(
                child: Text('No active batches expire in this period.'),
              );
            }
            return ListView.separated(
              itemCount: rows.length,
              separatorBuilder: (_, _) => const SizedBox(height: 4),
              itemBuilder: (context, index) {
                final row = rows[index];
                return PosDialogTile(
                  child: ListTile(
                    leading: const Icon(
                      Icons.event_busy_outlined,
                      color: Colors.amberAccent,
                    ),
                    title: Text(row.item),
                    subtitle: Text(
                      'Batch ${row.batch} · Expires ${row.expiry}',
                    ),
                    trailing: Text('${row.quantity} remaining'),
                  ),
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() => _future = _load()),
          child: const Text('Refresh'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
