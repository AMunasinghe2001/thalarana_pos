import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/admin/presentation/dashboard_action_helpers.dart';
import 'package:thalarana_pos/features/pos/data/repositories/pending_fulfillment_store.dart';
import 'package:thalarana_pos/features/pos/data/repositories/pending_handover_summary.dart';

void main() {
  test('no shift is distinct from negative expected cash', () {
    expect(cashDrawerAlertText(null), 'No shift is open');
    expect(cashDrawerAlertText(-3950000), 'Expected -Rs. 39500.00');
    expect(cashDrawerAlertText(0), 'Expected Rs. 0.00');
  });

  test('expiry counts only GRN lines with remaining linked stock', () {
    final lines = [
      {'purchase_item_id': 'active'},
      {'purchase_item_id': 'empty'},
      {'purchase_item_id': 'unlinked'},
    ];
    final batches = [
      {'supplier_purchase_item_id': 'active', 'remaining_quantity': 3},
      {'supplier_purchase_item_id': 'empty', 'remaining_quantity': 0},
      {'supplier_purchase_item_id': null, 'remaining_quantity': 8},
    ];
    expect(activeExpiringBatchCount(lines, batches), 1);
  });

  test('pending count matches local entries plus unissued bill batches', () {
    final local = [
      PendingFulfillment(
        orderNumber: 1,
        orderType: 'takeaway',
        totalCents: 100,
        createdAt: DateTime.utc(2026),
        itemSummary: const ['Tea x1'],
      ),
    ];
    final bills = <Map<String, dynamic>>[
      {
        'order_type': 'dining',
        'issued_at': null,
        'pending_batches': [
          {'issued_at': null},
          {'issued_at': '2026-12-01'},
          {'issued_at': null},
        ],
      },
      {
        'order_type': 'takeaway',
        'issued_at': '2026-12-01',
        'pending_batches': [
          {'issued_at': null},
        ],
      },
    ];
    expect(pendingHandoverCounts(local, bills), (total: 3, takeaway: 1));
  });

  test('query failure is unavailable rather than zero', () async {
    final errors = <String>[];
    final failed = await loadActionMetric<int>(
      'Expiry',
      () async => throw StateError('offline'),
      errors,
    );
    final zero = await loadActionMetric<int>(
      'Low stock',
      () async => 0,
      errors,
    );
    expect(failed, isNull);
    expect(zero, 0);
    expect(errors, ['Expiry']);
  });
}
