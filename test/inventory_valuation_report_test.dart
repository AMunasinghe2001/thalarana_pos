import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/admin/presentation/reports/inventory_report_page.dart';
import 'package:thalarana_pos/features/inventory/data/inventory_repository.dart';

void main() {
  test('stock valuation uses RPC item_name in table and chart', () {
    final lines = [
      StockValuationLine.fromJson({
        'item_name': 'Bottled Water 500ml',
        'category_name': 'Beverages',
        'stock_quantity': 3,
        'cost_known_quantity': 2,
        'cost_unknown_quantity': 1,
        'cost_value': 12.50,
        'retail_value': 30.00,
      }),
      StockValuationLine.fromJson({
        'item_name': 'Orange Soda 400ml',
        'category_name': 'Beverages',
        'stock_quantity': 0,
        'cost_known_quantity': 0,
        'cost_unknown_quantity': 0,
        'cost_value': 0,
        'retail_value': 0,
      }),
    ];

    final rows = inventoryValuationTableRows(lines, 5);
    expect(rows[0], [
      'Bottled Water 500ml',
      '3',
      'N/A',
      'N/A',
      'Rs. 12.50 known',
      'Rs. 30.00',
      'N/A',
      'Low stock',
    ]);
    expect(rows[1][0], 'Orange Soda 400ml');
    expect(rows[1][7], 'Sold out');

    final chart = inventoryStockValueChartItems(lines);
    expect(chart.map((item) => item.label), [
      'Bottled Water 500ml (3)',
      'Orange Soda 400ml (0)',
    ]);

    final totals = inventoryValuationTotals(lines);
    expect(totals.quantity, 3);
    expect(totals.costCents, 1250);
    expect(totals.retailCents, 3000);
    expect(totals.costUnknownQuantity, 1);
  });
}
