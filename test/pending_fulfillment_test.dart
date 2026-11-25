import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thalarana_pos/features/pos/data/repositories/pending_fulfillment_store.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('add, list and markFulfilled cycle works', () async {
    final store = PendingFulfillmentStore();

    // Initially empty
    expect(await store.pending(), isEmpty);

    // Add two orders
    await store.add(PendingFulfillment(
      orderNumber: 101,
      orderType: 'takeaway',
      totalCents: 150000,
      createdAt: DateTime.now().toUtc(),
      itemSummary: ['Mixed Fried Rice x1', 'Chicken Koththu x2'],
    ));
    await store.add(PendingFulfillment(
      orderNumber: 102,
      orderType: 'dining',
      totalCents: 85000,
      createdAt: DateTime.now().toUtc(),
      itemSummary: ['Egg Fried Rice x1'],
    ));

    var pending = await store.pending();
    expect(pending.length, 2);
    expect(pending[0].orderNumber, 101);
    expect(pending[1].orderNumber, 102);

    // Duplicate add is ignored
    await store.add(PendingFulfillment(
      orderNumber: 101,
      orderType: 'takeaway',
      totalCents: 150000,
      createdAt: DateTime.now().toUtc(),
      itemSummary: ['Mixed Fried Rice x1'],
    ));
    expect((await store.pending()).length, 2);

    // Mark fulfilled removes the order
    await store.markFulfilled(101);
    pending = await store.pending();
    expect(pending.length, 1);
    expect(pending[0].orderNumber, 102);

    // Mark the last one
    await store.markFulfilled(102);
    expect(await store.pending(), isEmpty);
  });

  test('clearOld removes expired orders and keeps recent ones', () async {
    final store = PendingFulfillmentStore();
    final now = DateTime.now().toUtc();

    await store.add(PendingFulfillment(
      orderNumber: 200,
      orderType: 'takeaway',
      totalCents: 50000,
      createdAt: now.subtract(const Duration(hours: 25)),
      itemSummary: ['Old order'],
    ));
    await store.add(PendingFulfillment(
      orderNumber: 201,
      orderType: 'dining',
      totalCents: 60000,
      createdAt: now.subtract(const Duration(hours: 1)),
      itemSummary: ['Recent order'],
    ));

    await store.clearOld();
    final pending = await store.pending();
    expect(pending.length, 1);
    expect(pending[0].orderNumber, 201);
  });

  test('displayNumber formats correctly for positive and negative numbers', () {
    final positive = PendingFulfillment(
      orderNumber: 42,
      orderType: 'takeaway',
      totalCents: 100000,
      createdAt: DateTime.now().toUtc(),
      itemSummary: [],
    );
    expect(positive.displayNumber, '#42');

    final negative = PendingFulfillment(
      orderNumber: -1732500000000,
      orderType: 'takeaway',
      totalCents: 100000,
      createdAt: DateTime.now().toUtc(),
      itemSummary: [],
    );
    expect(negative.displayNumber, 'LOCAL-1732500000000');
  });

  test('JSON round-trip preserves all fields', () {
    final original = PendingFulfillment(
      orderNumber: 55,
      orderType: 'party',
      totalCents: 250000,
      createdAt: DateTime.utc(2026, 11, 25, 12, 30),
      itemSummary: ['Fish Roll x3', 'Cola 400ml x2'],
    );
    final json = original.toJson();
    final restored = PendingFulfillment.fromJson(json);

    expect(restored.orderNumber, 55);
    expect(restored.orderType, 'party');
    expect(restored.totalCents, 250000);
    expect(restored.createdAt, DateTime.utc(2026, 11, 25, 12, 30));
    expect(restored.itemSummary, ['Fish Roll x3', 'Cola 400ml x2']);
  });
}
