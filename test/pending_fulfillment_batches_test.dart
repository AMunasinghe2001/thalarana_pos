import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thalarana_pos/features/pos/data/repositories/pending_fulfillment_store.dart';

void main() {
  test('issuing one paid update keeps the other update pending', () async {
    SharedPreferences.setMockInitialValues({});
    final store = PendingFulfillmentStore();
    final at = DateTime.utc(2026, 11, 26, 3);

    await store.add(PendingFulfillment(
      orderNumber: 5241,
      orderType: 'dining',
      totalCents: 147000,
      createdAt: at,
      itemSummary: const ['Prepare Kottu x1'],
      batchId: 'bill-1:0',
    ));
    await store.add(PendingFulfillment(
      orderNumber: 5241,
      orderType: 'dining',
      totalCents: 147000,
      createdAt: at.add(const Duration(minutes: 10)),
      itemSummary: const ['Prepare Kottu x1'],
      batchId: 'bill-1:1',
      isUpdate: true,
    ));

    expect((await store.pending()).length, 2);
    await store.markFulfilled(5241, batchId: 'bill-1:0');
    final remaining = await store.pending();
    expect(remaining, hasLength(1));
    expect(remaining.single.batchId, 'bill-1:1');
    expect(remaining.single.isUpdate, isTrue);
  });
}
