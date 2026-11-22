import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/features/accounts/data/cashier_shift_repository.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/accounts/presentation/cash_drawer_page.dart';

class _ShiftRepository implements CashierShiftRepository {
  @override
  SupabaseClient get client =>
      throw UnsupportedError('No backend in this test');

  @override
  Future<void> recordMovement({
    required String type,
    required int cents,
    required String reason,
  }) async => throw UnsupportedError('No cash movement in this test');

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

void main() {
  testWidgets('Continue opens and closes shifts through dialog transitions', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(tester.view.resetViewInsets);
    final repository = _ShiftRepository();
    await tester.pumpWidget(
      MaterialApp(home: CashDrawerPage(repository: repository)),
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
}
