import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/admin/presentation/reports/report_widgets.dart';

void main() {
  testWidgets('report table keeps data and footer rows visible', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ReportPaperPreview(
              reportTitle: 'Income & Expenses',
              subtitle: 'Period: November',
              kpis: [],
              columns: [
                'Date',
                'Income',
                'Amount',
                'Date',
                'Expense',
                'Amount',
              ],
              rows: [
                [
                  '2026-11-01',
                  'POS sales',
                  'Rs. 200.00',
                  '2026-11-01',
                  'Rent',
                  'Rs. 80.00',
                ],
                [
                  '2026-11-02',
                  'Delivery income',
                  'Rs. 50.00',
                  '2026-11-02',
                  'Transport',
                  'Rs. 20.00',
                ],
              ],
              totalRow: [
                'Total income',
                '',
                'Rs. 200.00',
                'Total expenses',
                '',
                'Rs. 80.00',
              ],
              balanceRow: ['Profit', '', 'Rs. 120.00', '', '', ''],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final table = find.byType(Table);
    expect(table, findsOneWidget);
    expect(tester.getSize(table).height, greaterThan(100));
    final tableRows = tester.widget<Table>(table).children;
    expect((tableRows[1].decoration as BoxDecoration).color, Colors.white);
    expect(
      (tableRows[2].decoration as BoxDecoration).color,
      reportAlternateRowColor,
    );
    expect(
      (tableRows[3].decoration as BoxDecoration).color,
      const Color(0xFFE4EBE6),
    );
    expect(
      (tableRows[4].decoration as BoxDecoration).color,
      const Color(0xFFE0F3E8),
    );
    for (final label in [
      'POS sales',
      'Delivery income',
      'Rent',
      'Total income',
      'Total expenses',
      'Profit',
    ]) {
      expect(find.text(label), findsOneWidget);
      expect(tester.getSize(find.text(label)).height, greaterThan(0));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty report still shows a zero total row', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ReportPaperPreview(
            reportTitle: 'Inventory',
            subtitle: 'Current stock',
            kpis: [],
            columns: ['Item', 'Stock Qty', 'Cost Value', 'Retail Value'],
            rows: [],
            totalRow: ['Total', '0', 'Rs. 0.00', 'Rs. 0.00'],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(Table), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(tester.getSize(find.byType(Table)).height, greaterThan(0));
    expect(tester.takeException(), isNull);
  });
}
