import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/features/accounts/data/cashier_shift_repository.dart';
import 'package:thalarana_pos/features/accounts/data/accounts_repository.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/accounts/presentation/cash_drawer_page.dart';
import 'package:thalarana_pos/features/pos/data/repositories/offline_order_store.dart';

class _OfflineStore extends OfflineOrderStore {
  @override
  Future<List<PendingOfflineOrder>> pending() async => [];
}

class _ShiftRepository implements CashierShiftRepository {
  @override
  SupabaseClient get client =>
      throw UnsupportedError('No backend in this test');

  @override
  Future<void> recordMovement({
    required String type,
    required int cents,
    required String reason,
    String? financeCategory,
    String? requestId,
  }) async {
    movementsSaved.add((type, cents, reason, financeCategory, requestId));
  }

  final movementsSaved = <(String, int, String, String?, String?)>[];

  CashierShift? shift;
  final openingAmounts = <int>[];
  final closingAmounts = <int>[];

  @override
  Future<CashierShift?> current() async => shift;

  @override
  Future<List<CashDrawerMovement>> movements({
    int limit = 50,
    ReportRange? range,
  }) async => [];

  @override
  Future<List<CashierShift>> recentShifts({
    int limit = 20,
    ReportRange? range,
  }) async => [];

  @override
  Future<void> open(int openingCashCents) async {
    openingAmounts.add(openingCashCents);
    shift = _makeShift(openingCashCents);
  }

  @override
  Future<CashierShift> close(int actualCashCents) async {
    closingAmounts.add(actualCashCents);
    return shift = _makeShift(shift!.openingCents, actual: actualCashCents);
  }

  CashierShift _makeShift(int opening, {int? actual}) => CashierShift(
    id: 'shift',
    openedAt: BusinessDate.today(),
    openingCents: opening,
    cashSalesCents: 0,
    supplierCashOutCents: 0,
    expenseCashOutCents: 0,
    paidInCents: 0,
    paidOutCents: 0,
    expectedCents: opening,
    orderCount: 0,
    closedAt: actual == null ? null : DateTime.now(),
    actualCents: actual,
    varianceCents: actual == null ? null : actual - opening,
  );
}

class _AccountsRepository implements AccountsRepository {
  @override
  SupabaseClient get client =>
      throw UnsupportedError('No backend in this test');

  @override
  Future<List<FinanceCategory>> fetchCategories(String type) async => [
    FinanceCategory(
      id: 'category',
      type: type,
      name: type == 'expense' ? 'Repairs & maintenance' : 'Other income',
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('Continue opens and closes shifts through dialog transitions', (
    tester,
  ) async {
    addTearDown(tester.view.resetViewInsets);
    final repository = _ShiftRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: CashDrawerPage(
          repository: repository,
          offlineOrderStore: _OfflineStore(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> submit(String label, String amount) async {
      final button = find.text(label);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), amount);
      tester.view.viewInsets = const FakeViewPadding(bottom: 120);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pump();
      tester.view.resetViewInsets();
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await submit('Open shift', '6500.25');
    expect(repository.openingAmounts, [650025]);
    expect(find.text('SHIFT IN PROGRESS'), findsOneWidget);

    await submit('Close shift & tally', '6500.00');
    expect(repository.closingAmounts, [650000]);
    expect(find.text('No shift is open'), findsOneWidget);
    expect(find.text('Open shift'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Cash paid out can create a linked expense with a category', (
    tester,
  ) async {
    final repository = _ShiftRepository()
      ..shift = _ShiftRepository()._makeShift(500000);
    await tester.pumpWidget(
      MaterialApp(
        home: CashDrawerPage(
          repository: repository,
          accountsRepository: _AccountsRepository(),
          offlineOrderStore: _OfflineStore(),
          adminView: true,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('Cash paid out').last);
    await tester.tap(find.text('Cash paid out').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cash transfer only').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Expense + cash out').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Repairs & maintenance').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '450.00');
    await tester.enterText(find.byType(TextFormField).at(1), 'Emergency cable');
    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();
    expect(repository.movementsSaved.single.$1, 'paid_out');
    expect(repository.movementsSaved.single.$2, 45000);
    expect(repository.movementsSaved.single.$4, 'Repairs & maintenance');
    expect(repository.movementsSaved.single.$5, isNotNull);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('Cash paid in').last);
    await tester.tap(find.text('Cash paid in').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cash transfer only').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other income + cash in').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other income').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '125.00');
    await tester.enterText(find.byType(TextFormField).at(1), 'Delivery fee');
    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();
    expect(repository.movementsSaved.last.$1, 'paid_in');
    expect(repository.movementsSaved.last.$2, 12500);
    expect(repository.movementsSaved.last.$4, 'Other income');
    expect(tester.takeException(), isNull);
  });
}
