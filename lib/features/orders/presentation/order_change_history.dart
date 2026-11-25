import 'package:flutter/material.dart';
import '../../../core/presentation/business_time.dart';

List<String> describeUnpaidEdit(Map<String, dynamic> edit) {
  final before = edit['previous_state'] as Map<String, dynamic>;
  final after = edit['updated_state'] as Map<String, dynamic>;
  Map<String, int> quantities(Map<String, dynamic> state) {
    final result = <String, int>{};
    for (final raw in state['display_items'] as List) {
      final line = raw as Map<String, dynamic>;
      final name = line['name'] as String;
      result.update(
        name,
        (count) => count + (line['quantity'] as num).toInt(),
        ifAbsent: () => (line['quantity'] as num).toInt(),
      );
    }
    return result;
  }

  final oldItems = quantities(before);
  final newItems = quantities(after);
  Map<String, int> extras(Map<String, dynamic> state) {
    final result = <String, int>{};
    for (final raw in state['display_items'] as List) {
      final line = raw as Map<String, dynamic>;
      for (final rawExtra in (line['modifiers'] as List?) ?? const []) {
        final extra = rawExtra as Map<String, dynamic>;
        final name = '${line['name']} + ${extra['name']}';
        result.update(
          name,
          (count) => count + (extra['quantity'] as num).toInt(),
          ifAbsent: () => (extra['quantity'] as num).toInt(),
        );
      }
    }
    return result;
  }

  final removed = <String>[];
  final added = <String>[];
  final portions = <String>[];
  for (final name in {...oldItems.keys, ...newItems.keys}) {
    final difference = (newItems[name] ?? 0) - (oldItems[name] ?? 0);
    if (difference == 0) continue;
    if ((oldItems[name] ?? 0) > 0 && (newItems[name] ?? 0) > 0) {
      portions.add('$name portions ${oldItems[name]} → ${newItems[name]}');
    } else if (difference > 0) {
      added.add('$name x$difference');
    } else {
      removed.add('$name x${-difference}');
    }
  }
  final changes = <String>[];
  changes.addAll(portions);
  final oldExtras = extras(before);
  final newExtras = extras(after);
  for (final name in {...oldExtras.keys, ...newExtras.keys}) {
    if (oldExtras[name] != newExtras[name]) {
      changes.add(
        '$name portions ${oldExtras[name] ?? 0} → ${newExtras[name] ?? 0}',
      );
    }
  }
  if (removed.length == 1 && added.length == 1) {
    changes.add('Changed ${removed.single} to ${added.single}');
  } else {
    changes.addAll(removed.map((item) => 'Removed $item'));
    changes.addAll(added.map((item) => 'Added $item'));
  }
  final oldDiscount = (before['discount_amount'] as num).toDouble();
  final newDiscount = (after['discount_amount'] as num).toDouble();
  if (oldDiscount != newDiscount) {
    changes.add(
      'Discount Rs. ${oldDiscount.toStringAsFixed(2)} → Rs. ${newDiscount.toStringAsFixed(2)}',
    );
  }
  final oldTotal = (before['total_amount'] as num).toDouble();
  final newTotal = (after['total_amount'] as num).toDouble();
  if (oldTotal != newTotal) {
    changes.add(
      'Total Rs. ${oldTotal.toStringAsFixed(2)} → Rs. ${newTotal.toStringAsFixed(2)}',
    );
  }
  return changes.isEmpty ? ['Order details updated'] : changes;
}

class OrderChangeHistory extends StatelessWidget {
  const OrderChangeHistory({super.key, required this.edits});
  final List<Map<String, dynamic>> edits;

  @override
  Widget build(BuildContext context) {
    if (edits.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 28),
        const Text(
          'Order changes',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        for (final edit in edits)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  sriLankaDateTime(
                    DateTime.parse(edit['changed_at'] as String),
                  ),
                  style: const TextStyle(
                    color: Colors.orangeAccent,
                    fontSize: 12,
                  ),
                ),
                for (final line in describeUnpaidEdit(edit)) Text('• $line'),
              ],
            ),
          ),
      ],
    );
  }
}
