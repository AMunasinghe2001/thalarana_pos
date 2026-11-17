import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/accounts/presentation/report_dashboard.dart';

void main() {
  for (final width in [480.0, 800.0, 1280.0]) {
    testWidgets(
      'accounts dashboard at $width shows a negative balance and void action',
      (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        FinanceEntry? selected;
        final report = BusinessReport.fromJson({
          'sales_cents': 10000,
          'discount_cents': 500,
          'income_cents': 1000,
          'expense_cents': 20000,
          'order_count': 2,
          'entry_count': 1,
          'entries': [
            {
              'id': 'entry',
              'entry_date': '2026-11-18',
              'entry_type': 'expense',
              'amount_cents': 20000,
              'category': 'Electricity',
              'note': 'Monthly bill',
              'voided_at': null,
            },
          ],
          'order_types': [
            {'label': 'takeaway', 'count': 2, 'amount_cents': 10000},
          ],
          'payments': [
            {'label': 'cash', 'count': 2, 'amount_cents': 10000},
          ],
          'trend': [
            {
              'date': '2026-11-18',
              'sales_cents': 10000,
              'income_cents': 1000,
              'expense_cents': 20000,
            },
          ],
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.pos,
            home: Scaffold(
              body: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: ReportDashboard(
                    report: report,
                    monthly: false,
                    onVoid: (entry) => selected = entry,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('-Rs. 90.00'), findsOneWidget);
        await tester.ensureVisible(find.text('Void'));
        await tester.tap(find.text('Void'));
        expect(selected?.id, 'entry');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
