import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';

void main() {
  test('realized profit stays unknown when any sale line has no cost', () {
    final summary = RealizedProfitSummary.fromJson({
      'net_sales': 4052.50,
      'known_cost': 2700.25,
      'unknown_lines': 2,
      'realized_profit': null,
    });
    expect(summary.netSalesCents, 405250);
    expect(summary.knownCostCents, 270025);
    expect(summary.unknownLines, 2);
    expect(summary.profitCents, isNull);
  });

  test('realized profit keeps signed cents when all costs are known', () {
    final summary = RealizedProfitSummary.fromJson({
      'net_sales': 100.00,
      'known_cost': 120.00,
      'unknown_lines': 0,
      'realized_profit': -20.00,
    });
    expect(summary.profitCents, -2000);
  });
}
