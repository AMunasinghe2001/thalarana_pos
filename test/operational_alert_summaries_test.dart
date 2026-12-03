import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/inventory/data/inventory_repository.dart';
import 'package:thalarana_pos/features/pos/data/repositories/unpaid_bill_repository.dart';

void main() {
  test('wastage separates reasons and never treats unknown cost as zero', () {
    final lines = [
      WastageLine(
        itemName: 'Water',
        quantity: 3,
        reason: 'damaged',
        note: '',
        createdAt: DateTime.utc(2026, 12, 2),
        currentUnitCost: 12.5,
      ),
      WastageLine(
        itemName: 'Juice',
        quantity: 2,
        reason: 'expired',
        note: '',
        createdAt: DateTime.utc(2026, 12, 2),
        currentUnitCost: null,
      ),
    ];
    final summary = WastageSummary.fromLines(lines);
    expect(summary.totalUnits, 5);
    expect(summary.knownCostCents, 3750);
    expect(summary.unknownCostUnits, 2);
    expect(summary.unitsByReason['damaged'], 3);
    expect(summary.unitsByReason['expired'], 2);
    expect(summary.knownCostByReason['damaged'], 3750);
    expect(summary.unknownUnitsByReason['expired'], 2);
    expect(lines.last.estimatedCostCents, isNull);
  });

  test('unpaid summary uses Colombo dates and identifies oldest bill', () {
    final summary = UnpaidBillsSummary.fromRows([
      {'created_at': '2026-12-02T20:00:00Z', 'total_amount': 10.25},
      {'created_at': '2026-10-31T20:00:00Z', 'total_amount': 20.00},
    ], today: DateTime.utc(2026, 12, 3));
    expect(summary.count, 2);
    expect(summary.totalCents, 3025);
    expect(summary.oldestDate, DateTime.utc(2026, 11, 1));
    expect(summary.oldestAgeDays, 32);
    expect(summary.over30DaysCount, 1);
  });
}
