import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/suppliers/presentation/supplier_activity_analysis.dart';

void main() {
  testWidgets(
    'supplier analysis combines purchases, split payments and returns',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final purchases = <Map<String, dynamic>>[
        {
          'id': 'purchase-1',
          'purchase_number': 21,
          'supplier_invoice': 'INV-21',
          'purchase_date': '2026-11-02',
          'total_cents': 100000,
          'balance_cents': 30000,
          'payments': [
            {
              'payment_date': '2026-11-05',
              'amount_cents': 40000,
              'payment_method': 'cash',
            },
            {
              'payment_date': '2026-11-10',
              'amount_cents': 30000,
              'payment_method': 'bank_transfer',
            },
          ],
        },
        {
          'id': 'purchase-2',
          'purchase_number': 20,
          'supplier_invoice': '',
          'purchase_date': '2026-10-28',
          'total_cents': 50000,
          'balance_cents': 0,
          'payments': [
            {
              'payment_date': '2026-11-03',
              'amount_cents': 10000,
              'payment_method': 'card',
            },
          ],
        },
      ];
      final returns = <Map<String, dynamic>>[
        {
          'return_number': 4,
          'purchase_number': 21,
          'return_date': '2026-11-07',
          'total_cents': 20000,
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: SupplierActivityAnalysisDialog(
              supplierName: 'Test Supplier',
              range: ReportRange(
                DateTime.utc(2026, 11, 1),
                DateTime.utc(2026, 11, 30),
              ),
              purchases: purchases,
              returns: returns,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Supplier activity · Test Supplier'), findsOneWidget);
      expect(find.text('Rs. 1000.00'), findsAtLeastNWidgets(1));
      expect(find.text('Rs. 800.00'), findsAtLeastNWidgets(1));
      expect(find.text('Rs. 200.00'), findsAtLeastNWidgets(1));
      expect(find.text('Rs. 300.00'), findsAtLeastNWidgets(1));
      expect(
        find.text(
          '3 payments across 2 invoices · average 6 days after purchase.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Purchases, payments & returns over time'),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is SingleChildScrollView &&
              widget.scrollDirection == Axis.horizontal,
        ),
        findsNothing,
      );
      expect(find.text('Purchase #21'), findsOneWidget);
      expect(find.text('Payment · Purchase #20'), findsOneWidget);
      expect(find.text('Return #4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
