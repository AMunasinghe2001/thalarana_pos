import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/suppliers/data/grn_repository.dart';

void main() {
  test('pack costs include free individual units', () {
    final result = getEffectiveUnitCost({
      'purchase_item': {
        'quantity': 2,
        'units_per_purchase_unit': 12,
        'free_stock_units': 6,
        'unit_cost': 600,
        'subtotal': 1200,
        'selling_price': 60,
      },
    });
    expect(result?.totalUnits, 30);
    expect(result?.lineCostCents, 120000);
    expect(result?.effectiveUnitCost, 40);
    expect(result?.batchRetailCents, 180000);
    expect(result?.expectedBatchProfitCents, 60000);
  });

  test('missing cost remains unknown', () {
    expect(
      getEffectiveUnitCost({
        'purchase_item': {
          'quantity': 1,
          'units_per_purchase_unit': 12,
          'free_stock_units': 0,
          'unit_cost': null,
        },
      }),
      isNull,
    );
  });
}
