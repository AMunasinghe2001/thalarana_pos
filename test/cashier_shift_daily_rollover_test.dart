import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/accounts/data/cashier_shift_repository.dart';

void main() {
  CashierShift shiftOpenedAt(DateTime openedAt) => CashierShift.fromJson({
    'id': 'shift-1',
    'opened_at': openedAt.toIso8601String(),
    'opening_cash_cents': 0,
  });

  test('next Sri Lanka business day needs rollover before 24 hours', () {
    final opened = DateTime.utc(2026, 11, 26, 15, 49); // 21:19 Sri Lanka
    final afterMidnight = DateTime.utc(2026, 11, 26, 18, 59); // 00:29 next day
    final shift = shiftOpenedAt(opened);

    expect(shift.needsDailyRollover(afterMidnight), isTrue);
    expect(afterMidnight.difference(opened).inHours, 3);
    expect(
      shift.needsDailyRollover(DateTime.utc(2026, 11, 26, 18, 29)),
      isFalse,
    );
  });

  test('closed shifts do not need rollover', () {
    final shift = CashierShift.fromJson({
      'id': 'shift-1',
      'opened_at': DateTime.utc(2026, 11, 26, 15).toIso8601String(),
      'closed_at': DateTime.utc(2026, 11, 26, 18, 30).toIso8601String(),
      'opening_cash_cents': 0,
    });
    expect(shift.needsDailyRollover(DateTime.utc(2026, 11, 27, 10)), isFalse);
  });
}
