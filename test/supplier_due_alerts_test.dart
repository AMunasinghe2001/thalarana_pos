import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/admin/presentation/admin_dashboard.dart';
import 'package:thalarana_pos/features/admin/presentation/supplier_due_alerts_panel.dart';

void main() {
  group('computeSupplierDueAlerts', () {
    test('calculates 3-day due dates, countdowns, and balances with returns/credits', () {
      final today = DateTime.utc(2026, 12, 1);

      final alerts = computeSupplierDueAlerts(
        today: today,
        purchases: [
          // 5 days ago -> due 2026-11-29 -> overdue by 2 days (partial payment)
          {
            'id': 'p1',
            'purchase_number': 11,
            'supplier_id': 's1',
            'supplier_invoice': 'INV-11',
            'purchase_date': '2026-11-26',
            'total_amount': 300.00,
            'supplier': {'name': 'Overdue Foods'},
            'payments': [
              {'amount': 100.00},
            ],
          },
          // 3 days ago -> due 2026-12-01 -> due today
          {
            'id': 'p2',
            'purchase_number': 12,
            'supplier_id': 's2',
            'supplier_invoice': 'INV-12',
            'purchase_date': '2026-11-28',
            'total_amount': 250.00,
            'supplier': {'name': 'Today Beverages'},
            'payments': [],
          },
          // 2 days ago -> due 2026-12-02 -> 1 day left (reduced by direct return & applied credit)
          {
            'id': 'p3',
            'purchase_number': 13,
            'supplier_id': 's3',
            'supplier_invoice': '',
            'purchase_date': '2026-11-29',
            'total_amount': 500.00,
            'supplier': {'name': 'Ceylon Dairy'},
            'payments': [
              {'amount': 100.00},
            ],
          },
          // Fully settled via payment + return -> excluded
          {
            'id': 'p4',
            'purchase_number': 14,
            'supplier_id': 's4',
            'supplier_invoice': 'INV-14',
            'purchase_date': '2026-11-25',
            'total_amount': 400.00,
            'supplier': {'name': 'Settled Co'},
            'payments': [
              {'amount': 300.00},
            ],
          },
        ],
        directReturns: [
          {'purchase_id': 'p3', 'total_amount': 50.00},
          {'purchase_id': 'p4', 'total_amount': 100.00},
        ],
        appliedCredits: [
          {'purchase_id': 'p3', 'amount': 25.00},
        ],
      );

      expect(alerts, hasLength(3));

      expect(alerts[0].purchaseNumber, 11);
      expect(alerts[0].dueDate, DateTime.utc(2026, 11, 29));
      expect(alerts[0].daysRemaining, -2);
      expect(alerts[0].dueStatusLabel, 'Overdue by 2 days');
      expect(alerts[0].outstandingCents, 20000);

      expect(alerts[1].purchaseNumber, 12);
      expect(alerts[1].dueDate, DateTime.utc(2026, 12, 1));
      expect(alerts[1].daysRemaining, 0);
      expect(alerts[1].dueStatusLabel, 'Due today');
      expect(alerts[1].outstandingCents, 25000);

      expect(alerts[2].purchaseNumber, 13);
      expect(alerts[2].dueDate, DateTime.utc(2026, 12, 2));
      expect(alerts[2].daysRemaining, 1);
      expect(alerts[2].dueStatusLabel, '1 day left');
      expect(alerts[2].outstandingCents, 32500); // 500 - 100 - 50 - 25 = 325

      final summary = SupplierDueSummary(alerts);
      expect(summary.overdueCount, 1);
      expect(summary.dueTodayCount, 1);
      expect(summary.upcomingCount, 1);
      expect(summary.overdueCents, 20000);
      expect(summary.dueTodayCents, 25000);
      expect(summary.upcomingCents, 32500);
      expect(summary.totalDueCents, 77500);
    });
  });

  testWidgets('AdminDashboard renders SupplierDueAlertsPanel and navigates on tap', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    String? tappedSupplierId;
    DateTime? tappedPurchaseDate;

    final alerts = [
      SupplierDueAlert(
        purchaseId: 'p1',
        purchaseNumber: 19,
        supplierId: 'sup-1',
        supplierName: 'Ceylon Beverages (Pvt) Ltd',
        supplierInvoice: 'CB-10491',
        purchaseDate: DateTime.utc(2026, 11, 28),
        dueDate: DateTime.utc(2026, 12, 1),
        daysRemaining: 0,
        totalCents: 3120000,
        outstandingCents: 2120000,
      ),
      SupplierDueAlert(
        purchaseId: 'p2',
        purchaseNumber: 20,
        supplierId: 'sup-2',
        supplierName: 'Highland Dairy',
        supplierInvoice: 'HD-88',
        purchaseDate: DateTime.utc(2026, 11, 30),
        dueDate: DateTime.utc(2026, 12, 3),
        daysRemaining: 2,
        totalCents: 1850000,
        outstandingCents: 1850000,
      ),
    ];

    final emptyReport = BusinessReport.fromJson({
      'sales_cents': 0,
      'income_cents': 0,
      'expense_cents': 0,
      'discount_cents': 0,
      'order_count': 0,
      'entry_count': 0,
      'entries': [],
      'trend': [],
      'payments': [],
      'order_types': [],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.pos,
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminDashboard(
              report: emptyReport,
              supplierDueSummary: SupplierDueSummary(alerts),
              onOpenSupplier: (supplierId, purchaseDate) {
                tappedSupplierId = supplierId;
                tappedPurchaseDate = purchaseDate;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Supplier payment reminders (2)'), findsOneWidget);
    expect(find.text('Due today'), findsOneWidget);
    expect(find.text('2 days left'), findsOneWidget);
    expect(find.text('Purchased 2026-11-28 · Due 2026-12-01'), findsOneWidget);
    expect(find.text('Rs. 21200.00'), findsOneWidget);

    await tester.tap(find.text('Ceylon Beverages (Pvt) Ltd · Purchase #19 · Inv CB-10491'));
    await tester.pumpAndSettle();

    expect(tappedSupplierId, 'sup-1');
    expect(tappedPurchaseDate, DateTime.utc(2026, 11, 28));
  });
}
