import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/admin/presentation/reports/finance_report_page.dart';

BusinessReport _report(List<String> types, {int expense = 0}) =>
    BusinessReport.fromJson({
      'sales_cents': 10000,
      'discount_cents': 0,
      'income_cents': 0,
      'expense_cents': expense,
      'order_count': 1,
      'entry_count': types.length,
      'entries': [
        for (var i = 0; i < types.length; i++)
          {
            'id': 'entry-$i',
            'entry_date': '2026-12-01',
            'entry_type': types[i],
            'amount_cents': 100,
            'category': 'category-$i',
            'note': '',
          },
      ],
      'order_types': [],
      'payments': [],
      'trend': [],
    });

void main() {
  test('finance ledger pads missing income and expense cells', () {
    for (final types in [
      ['expense', 'expense', 'expense'],
      ['income', 'income', 'income'],
      <String>[],
    ]) {
      final rows = financeLedgerRows(_report(types));
      expect(rows, isNotEmpty);
      expect(rows.every((row) => row.length == 6), isTrue);
      expect(rows.first.take(3), [
        '-',
        'POS sales (period total)',
        'Rs. 100.00',
      ]);
      if (types.contains('expense')) {
        expect(rows.first[3], '2026-12-01');
      }
    }
  });

  test('finance footer matches full-period totals for profit and loss', () {
    final profit = _report(const [], expense: 4000);
    expect(financeLedgerTotals(profit), [
      '',
      'Total income (period)',
      'Rs. 100.00',
      '',
      'Total expenses (period)',
      'Rs. 40.00',
    ]);
    expect(financeLedgerBalance(profit), [
      '',
      'Profit / Surplus (period)',
      'Rs. 60.00',
      '',
      '',
      '',
    ]);

    final loss = _report(const [], expense: 12000);
    expect(financeLedgerBalance(loss), [
      '',
      'Loss / Deficit (period)',
      '-Rs. 20.00',
      '',
      '',
      '',
    ]);
  });

  test('finance ledger uses every fetched entry beyond overview limit', () {
    final report = _report(const []);
    final entries = _report(List.filled(225, 'expense')).entries;
    final rows = financeLedgerRows(report, entries: entries);
    expect(rows.length, 225);
    expect(rows.last[4], 'category-224');
    expect(rows.every((row) => row.length == 6), isTrue);
    expect(financeLedgerNote, contains('all non-voided finance entries'));
  });
}
