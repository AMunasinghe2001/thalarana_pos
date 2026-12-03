import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/core/widgets/pos_dialog.dart';
import 'package:thalarana_pos/features/pos/data/repositories/pending_fulfillment_store.dart';
import 'package:thalarana_pos/features/pos/data/repositories/unpaid_bill_repository.dart';
import 'package:thalarana_pos/features/pos/presentation/widgets/pending_orders_dialog.dart';

class _PendingStore extends PendingFulfillmentStore {
  _PendingStore(this.orders);
  final List<PendingFulfillment> orders;

  @override
  Future<void> clearOld({Duration maxAge = const Duration(hours: 24)}) async {}

  @override
  Future<List<PendingFulfillment>> pending() async => orders;

  @override
  Future<void> markFulfilled(int orderNumber, {String? batchId}) async {
    orders.removeWhere((order) => order.orderNumber == orderNumber);
  }
}

class _UnpaidBills extends UnpaidBillRepository {
  _UnpaidBills(super.client);
  final bills = <Map<String, dynamic>>[];

  @override
  Future<List<Map<String, dynamic>>> pending() async => bills;

  @override
  Future<void> markIssued(
    String id,
    int revision,
    List<dynamic> batches,
    int batchIndex,
  ) async {
    final bill = bills.singleWhere((bill) => bill['id'] == id);
    (bill['pending_batches'] as List)[batchIndex]['issued_at'] = DateTime.now()
        .toUtc()
        .toIso8601String();
  }
}

void main() {
  testWidgets('cards fit a compact 320px viewport', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = SupabaseClient('http://localhost:54321', 'test-key');
    final now = DateTime.now().toUtc();
    final store = _PendingStore([
      PendingFulfillment(
        orderNumber: 5361,
        orderType: 'takeaway',
        totalCents: 120000,
        createdAt: now,
        itemSummary: const ['Prepare Rice x1'],
      ),
    ]);
    final unpaid = _UnpaidBills(client);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showPendingOrdersDialog(
                context,
                store,
                unpaidBills: unpaid,
                onChanged: () {},
              ),
              child: const Text('Open pending'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open pending'));
    await tester.pumpAndSettle();
    expect(find.text('PAID'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('pending-orders-list'))).height,
      lessThan(280),
    );
    expect(tester.takeException(), isNull);
    unpaid.bills.add({
      'id': 'unpaid-1',
      'order_number': 5320,
      'order_type': 'dining',
      'created_at': now.toIso8601String(),
      'revision': 0,
      'issued_at': null,
      'pending_batches': [
        {
          'at': now.toIso8601String(),
          'source': 'original',
          'issued_at': null,
          'changes': [
            {'kind': 'add', 'name': 'Tea', 'quantity': 1},
          ],
        },
      ],
    });
    await tester.ensureVisible(find.text('Issued'));
    await tester.tap(find.text('Issued'));
    await tester.pumpAndSettle();
    expect(find.text('UNPAID'), findsOneWidget);
    expect(tester.takeException(), isNull);
    client.auth.stopAutoRefresh();
    await tester.pumpWidget(const SizedBox());
  });

  for (final theme in [AppTheme.light, AppTheme.pos]) {
    testWidgets('paid and unpaid share card structure in ${theme.brightness}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(600, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = SupabaseClient('http://localhost:54321', 'test-key');
      final now = DateTime.now().toUtc();
      final store = _PendingStore([
        PendingFulfillment(
          orderNumber: 5361,
          orderType: 'takeaway',
          totalCents: 120000,
          createdAt: now,
          itemSummary: const ['Prepare Rice x1'],
        ),
      ]);
      final unpaid = _UnpaidBills(client)
        ..bills.add({
          'id': 'unpaid-1',
          'order_number': 5320,
          'order_type': 'dining',
          'created_at': now.toIso8601String(),
          'revision': 0,
          'issued_at': null,
          'pending_batches': [
            {
              'at': now.toIso8601String(),
              'source': 'original',
              'issued_at': null,
              'changes': [
                {'kind': 'add', 'name': 'Tea', 'quantity': 1},
              ],
            },
          ],
        });
      var changed = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showPendingOrdersDialog(
                  context,
                  store,
                  unpaidBills: unpaid,
                  onChanged: () => changed++,
                ),
                child: const Text('Open pending'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open pending'));
      await tester.pumpAndSettle();
      final paidCard = find.ancestor(
        of: find.text('PAID'),
        matching: find.byType(PosDialogTile),
      );
      final unpaidCard = find.ancestor(
        of: find.text('UNPAID'),
        matching: find.byType(PosDialogTile),
      );
      for (final card in [paidCard, unpaidCard]) {
        expect(card, findsOneWidget);
        expect(
          find.descendant(of: card, matching: find.byType(FilledButton)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('Issued')),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(of: paidCard, matching: find.text('#5361')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: unpaidCard, matching: find.text('#5320')),
        findsOneWidget,
      );
      expect(find.text('Order #5361'), findsOneWidget);
      expect(find.text('Order #5320'), findsOneWidget);
      expect(find.text('Prepare Rice x1'), findsOneWidget);
      expect(find.text('Prepare Tea x1'), findsOneWidget);
      final paidColor = tester.widget<Text>(find.text('PAID')).style!.color;
      final unpaidColor = tester.widget<Text>(find.text('UNPAID')).style!.color;
      expect(paidColor, isNot(unpaidColor));
      expect(tester.takeException(), isNull);

      await tester.tap(
        find.descendant(of: unpaidCard, matching: find.text('Issued')),
      );
      await tester.pumpAndSettle();
      expect(find.text('UNPAID'), findsNothing);
      expect(changed, 1);
      await tester.tap(
        find.descendant(of: paidCard, matching: find.text('Issued')),
      );
      await tester.pumpAndSettle();
      expect(find.text('PAID'), findsNothing);
      expect(changed, 2);
      expect(tester.takeException(), isNull);
      client.auth.stopAutoRefresh();
      await tester.pumpWidget(const SizedBox());
    });
  }
}
