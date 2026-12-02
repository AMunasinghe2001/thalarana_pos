import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/suppliers/data/grn_repository.dart';

void main() {
  Map<String, dynamic> line({
    String? itemId = 'item-1',
    int received = 30,
    int accepted = 30,
    int damaged = 0,
    int short = 0,
    int free = 6,
    num? price = 60,
    String status = 'accepted',
  }) => {
    'received_quantity': received,
    'accepted_quantity': accepted,
    'damaged_quantity': damaged,
    'short_quantity': short,
    'quality_status': status,
    'purchase_item': {
      'item_id': itemId,
      'description': 'Test item',
      'quantity': 2,
      'units_per_purchase_unit': 12,
      'free_stock_units': free,
      'unit_cost': 600,
      'subtotal': 1200,
      'selling_price': price,
    },
  };

  test('damaged and short units reduce retail but keep invoiced cost', () {
    final report = GrnReportLine(line(damaged: 2, short: 3));
    expect(report.saleableUnits, 25);
    expect(report.free, 6);
    expect(report.purchaseCostCents, 120000);
    expect(report.expectedRetailCents, 150000);
    expect(report.expectedProfitCents, 30000);
    expect(report.status, 'Accepted');
  });

  test('unlinked supply is not reported as a missing selling price', () {
    final supply = GrnReportLine(line(itemId: null, price: null));
    final sellableMissingPrice = GrnReportLine(line(price: null));
    final summary = GrnReportSummary([supply, sellableMissingPrice]);
    expect(supply.sellable, isFalse);
    expect(supply.expectedRetailCents, isNull);
    expect(summary.supplies, 1);
    expect(summary.missingPrice, 1);
    expect(summary.supplyCost, 120000);
    expect(summary.sellableProfit, isNull);
  });

  test('rejected quality has no expected retail but retains purchase cost', () {
    final report = GrnReportLine(line(status: 'rejected'));
    expect(report.saleableUnits, 0);
    expect(report.expectedRetailCents, 0);
    expect(report.expectedProfitCents, -120000);
    expect(report.status, 'Rejected');
  });

  test(
    'legacy fractional supply retains invoice cost without a unit conversion',
    () {
      final report = GrnReportLine({
        'received_quantity': 0,
        'accepted_quantity': 0,
        'purchase_item': {
          'item_id': null,
          'quantity': 0.5,
          'units_per_purchase_unit': 1,
          'free_stock_units': 0,
          'unit_cost': 100,
          'subtotal': 50,
          'selling_price': null,
        },
      });
      expect(report.cost, isNull);
      expect(report.purchaseCostCents, 5000);
      expect(GrnReportSummary([report]).supplyCost, 5000);
      expect(GrnReportSummary([report]).missingCost, 0);
      expect(GrnReportSummary([report]).missingUnitCost, 1);
    },
  );
}
