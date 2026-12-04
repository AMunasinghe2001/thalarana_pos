import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/admin/presentation/daily_report_panel.dart';
import 'package:thalarana_pos/features/admin/presentation/reports/report_widgets.dart';

void main() {
  BusinessReport sampleDayReport() => BusinessReport.fromJson({
    'sales_cents': 150000,
    'income_cents': 20000,
    'expense_cents': 45000,
    'discount_cents': 5000,
    'order_count': 4,
    'entry_count': 2,
    'entries': [
      {
        'id': 'e1',
        'entry_date': '2026-12-02',
        'entry_type': 'income',
        'amount_cents': 20000,
        'category': 'Delivery tip',
        'note': 'Event delivery',
      },
      {
        'id': 'e2',
        'entry_date': '2026-12-02',
        'entry_type': 'expense',
        'amount_cents': 45000,
        'category': 'Supplier payment',
        'note': 'Paid Highland Dairy',
      },
    ],
    'expenses': [
      {'label': 'Supplier payment', 'count': 1, 'amount_cents': 45000},
    ],
    'trend': [],
    'payments': [
      {'label': 'cash', 'count': 3, 'amount_cents': 110000},
      {'label': 'card', 'count': 1, 'amount_cents': 40000},
    ],
    'order_types': [
      {'label': 'takeaway', 'count': 3, 'amount_cents': 110000},
      {'label': 'dining', 'count': 1, 'amount_cents': 40000},
    ],
  });

  test(
    'DailyProfitSummary.fromJson parses known and incomplete cost states',
    () {
      final complete = DailyProfitSummary.fromJson({
        'known_cost': 900.0,
        'unknown_lines': 0,
        'realized_profit': 600.0,
      });
      expect(complete.knownCostCents, 90000);
      expect(complete.unknownLines, 0);
      expect(complete.realizedProfitCents, 60000);

      final incomplete = DailyProfitSummary.fromJson({
        'known_cost': 500.0,
        'unknown_lines': 2,
        'realized_profit': null,
      });
      expect(incomplete.knownCostCents, 50000);
      expect(incomplete.unknownLines, 2);
      expect(incomplete.realizedProfitCents, isNull);
    },
  );

  test(
    'daily PDF sections retain each visible breakdown and avoid double counting',
    () {
      final report = sampleDayReport();
      const extras = DailyExtrasSummary(
        supplierPayments: [
          DailySupplierPayment(
            supplierName: 'Highland Dairy',
            purchaseNumber: 17,
            invoice: 'HD-9207',
            method: 'cash',
            amountCents: 45000,
          ),
        ],
        voidedOrders: [
          DailyVoidedOrder(
            amountCents: 85000,
            method: 'cash',
            reason: 'Changed order',
          ),
        ],
        voidCount: 1,
      );
      final sections = dailyReportPdfSections(report, extras, [
        ProductSales.fromJson({
          'item_name': 'Chicken Fried Rice',
          'quantity_sold': 2,
          'amount_cents': 150000,
        }),
      ]);
      expect(sections.length, 10);
      expect(sections[0].rows.first, ['Cash', '3', 'Rs. 1100.00']);
      expect(sections[1].rows.first.first, 'Takeaway');
      expect(sections[2].rows.first, [
        'Delivery tip',
        'Event delivery',
        'Rs. 200.00',
      ]);
      expect(
        sections[4].rows.first,
        containsAll(['Highland Dairy', 'HD-9207']),
      );
      expect(sections[5].total!.last, 'Rs. 450.00');
      expect(
        sections[6].rows.any(
          (row) => row[0] == 'Cashier shifts' && row[1] == 'No shift',
        ),
        isTrue,
      );
      expect(sections[8].rows.first[1], 'Changed order');
      expect(sections[9].total, ['Shown items total', '2', 'Rs. 1500.00']);
    },
  );

  test('daily PDF builds a paginated document with all sections', () async {
    final products = List.generate(
      45,
      (i) => ProductSales.fromJson({
        'item_name': 'Item $i',
        'quantity_sold': 1,
        'amount_cents': 10000,
      }),
    );
    final bytes = await buildDailyReportPdf(
      date: DateTime.utc(2026, 12, 2),
      report: sampleDayReport(),
      extras: const DailyExtrasSummary(
        profit: DailyProfitSummary(
          knownCostCents: 50000,
          unknownLines: 2,
          realizedProfitCents: null,
        ),
      ),
      products: products,
      settings: const ReportPresentationSettings(showLogo: false),
    );
    expect(bytes.length, greaterThan(5000));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  testWidgets(
    'DailyReportPanel renders supplier payments, cash drawer, and profit',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.pos,
          home: Scaffold(
            body: SingleChildScrollView(
              child: DailyReportPanel(
                date: DateTime.utc(2026, 12, 2),
                report: sampleDayReport(),
                topProducts: [
                  ProductSales.fromJson({
                    'item_name': 'Chicken Fried Rice',
                    'quantity_sold': 2,
                    'amount_cents': 150000,
                  }),
                ],
                extrasSummary: const DailyExtrasSummary(
                  profit: DailyProfitSummary(
                    knownCostCents: 90000,
                    unknownLines: 0,
                    realizedProfitCents: 60000,
                  ),
                  supplierPayments: [
                    DailySupplierPayment(
                      supplierName: 'Highland Dairy',
                      purchaseNumber: 17,
                      invoice: 'HD-9207',
                      method: 'cash',
                      amountCents: 45000,
                    ),
                  ],
                  supplierReturns: [
                    DailySupplierReturn(
                      supplierName: 'Highland Dairy',
                      returnNumber: 4,
                      amountCents: 12000,
                      note: 'Damaged cartons',
                    ),
                  ],
                  voidedOrders: [
                    DailyVoidedOrder(
                      amountCents: 85000,
                      method: 'cash',
                      reason: 'Customer changed order',
                    ),
                  ],
                  voidCount: 1,
                  shiftCount: 1,
                  openingCashCents: 100000,
                  expectedCashCents: 165000,
                  actualCashCents: 165000,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Action needed'), findsNothing);
      expect(find.text('Supplier payment reminders'), findsNothing);
      expect(find.text('Daily summary · 2026-12-02'), findsOneWidget);
      expect(
        find.text('SUPPLIER PAYMENTS (INCLUDED IN EXPENSES)'),
        findsOneWidget,
      );
      expect(find.text('Highland Dairy'), findsOneWidget);
      expect(find.text('Day operations & cash drawer'), findsOneWidget);
      expect(find.text('Returns & voids on this day'), findsOneWidget);
      expect(find.text('Highland Dairy · Return #4'), findsOneWidget);
      expect(find.text('Customer changed order'), findsOneWidget);
      expect(find.text('Rs. 600.00'), findsOneWidget);
      expect(find.text('Chicken Fried Rice'), findsOneWidget);
    },
  );

  testWidgets('DailyReportPanel surfaces N/A when cost snapshots are missing', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.pos,
        home: Scaffold(
          body: SingleChildScrollView(
            child: DailyReportPanel(
              date: DateTime.utc(2026, 12, 2),
              report: sampleDayReport(),
              extrasSummary: const DailyExtrasSummary(
                profit: DailyProfitSummary(
                  knownCostCents: 50000,
                  unknownLines: 2,
                  realizedProfitCents: null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('N/A'), findsOneWidget);
    expect(
      find.text('2 line(s) missing cost · Known Rs. 500.00'),
      findsOneWidget,
    );
  });
}
