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
      'Rs. 12.50 resolved',
      'Rs. 30.00',
      'N/A',
      'Low stock',
      'Estimated 2 / Missing 1',
    ]);
    expect(rows[1][0], 'Orange Soda 400ml');
    expect(rows[1][7], 'Sold out');
    expect(rows[1][8], 'No stock');

    final chart = inventoryStockValueChartItems(lines);
    expect(chart.map((item) => item.label), [
      'Bottled Water 500ml (3)',
      'Orange Soda 400ml (0)',
    ]);

    final totals = inventoryValuationTotals(lines);
    expect(totals.quantity, 3);
    expect(totals.costCents, 1250);
    expect(totals.knownCostCents, 0);
    expect(totals.estimatedCostCents, 1250);
    expect(totals.retailCents, 3000);
    expect(totals.costUnknownQuantity, 1);
  });

  test(
    'valuation separates exact GRN, latest purchase, default and unknown',
    () {
      StockValuationLine line({
        required int known,
        required int history,
        required int fallback,
        required int unknown,
      }) => StockValuationLine.fromJson({
        'item_name': 'Item',
        'stock_quantity': known + history + fallback + unknown,
        'cost_known_quantity': known,
        'cost_estimated_quantity': history + fallback,
        'cost_history_quantity': history,
        'cost_default_quantity': fallback,
        'cost_unknown_quantity': unknown,
        'known_cost_value': known * 10,
        'estimated_cost_value': (history + fallback) * 12,
        'cost_value': known * 10 + (history + fallback) * 12,
        'retail_value': (known + history + fallback + unknown) * 20,
        'expected_profit_on_stock': unknown == 0
            ? (known + history + fallback) * 20 -
                  known * 10 -
                  (history + fallback) * 12
            : null,
      });
      expect(
        inventoryCostStatus(
          line(known: 2, history: 0, fallback: 0, unknown: 0),
        ),
        'Known (linked GRN)',
      );
      expect(
        inventoryCostStatus(
          line(known: 0, history: 2, fallback: 0, unknown: 0),
        ),
        'Estimated (latest purchase)',
      );
      expect(
        inventoryCostStatus(
          line(known: 0, history: 0, fallback: 2, unknown: 0),
        ),
        'Estimated (default cost)',
      );
      expect(
        inventoryCostStatus(
          line(known: 0, history: 0, fallback: 0, unknown: 2),
        ),
        'Unknown',
      );
      final mixed = line(known: 1, history: 1, fallback: 1, unknown: 1);
      expect(
        inventoryCostStatus(mixed),
        'Known 1 / Est. latest 1 / Est. default 1 / Missing 1',
      );
      expect(inventoryValuationTotals([mixed]).expectedProfitCents, isNull);
      expect(inventoryValuationTotals([mixed]).knownCostCents, 1000);
      expect(inventoryValuationTotals([mixed]).estimatedCostCents, 2400);
    },
  );
}
