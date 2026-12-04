import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/admin/presentation/admin_dashboard.dart';

BusinessReport report(int payments, int services) => BusinessReport.fromJson({
  'sales_cents': payments == 0 ? 0 : 120000,
  'income_cents': 0,
  'expense_cents': 0,
  'discount_cents': 0,
  'order_count': payments == 0 ? 0 : 12,
  'entry_count': 0,
  'entries': [],
  'trend': [],
  'payments': [
    for (var i = 0; i < payments; i++)
      {
        'label': ['cash', 'card', 'transfer', 'other'][i],
        'count': 12 ~/ payments,
        'amount_cents': 120000 ~/ payments,
      },
  ],
  'order_types': [
    for (var i = 0; i < services; i++)
      {
        'label': ['takeaway', 'dining', 'party', 'other'][i],
        'count': 12 ~/ services,
        'amount_cents': 120000 ~/ services,
      },
  ],
});

Finder panel(String title) => find
    .ancestor(of: find.text(title), matching: find.byType(DashboardPanel))
    .first;

void main() {
  for (final theme in [AppTheme.light, AppTheme.pos]) {
    testWidgets('action tiles keep equal bounds with short and long text', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Scaffold(
            body: Wrap(
              children: const [
                ActionNeededTile(
                  Icons.warning_amber_rounded,
                  Colors.orange,
                  'Low stock',
                  '2 items need replenishing',
                ),
                ActionNeededTile(
                  Icons.storefront_outlined,
                  Colors.red,
                  'Supplier dues',
                  '6 overdue · 0 due today · Rs. 138300.00',
                ),
              ],
            ),
          ),
        ),
      );
      final shortTile = tester.getRect(find.byType(ActionNeededTile).first);
      final longTile = tester.getRect(find.byType(ActionNeededTile).last);
      expect(shortTile.size, longTile.size);
      expect(shortTile.height, 108);
      expect(tester.takeException(), isNull);
    });
  }

  for (final theme in [AppTheme.light, AppTheme.pos]) {
    testWidgets('KPI surfaces follow ${theme.brightness} appearance', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdminDashboard(report: report(1, 1)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final card = tester.widget<AnimatedContainer>(
        find
            .descendant(
              of: panel('Net sales'),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      expect(
        (card.decoration! as BoxDecoration).color,
        PosPalette(dark: theme.brightness == Brightness.dark).panel,
      );
      expect(tester.takeException(), isNull);
    });
  }
  for (final counts in [(4, 1), (1, 4), (0, 0)]) {
    testWidgets(
      'breakdown panels share bounds with ${counts.$1} payments and ${counts.$2} services',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.pos,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(1.3)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: AdminDashboard(report: report(counts.$1, counts.$2)),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final payments = tester.getRect(panel('Payment mix'));
        final services = tester.getRect(panel('Orders by service'));
        expect(payments.top, services.top);
        expect(payments.bottom, services.bottom);
        expect(payments.width, services.width);
        expect(tester.takeException(), isNull);
        tester.view.physicalSize = const Size(600, 960);
        await tester.pumpAndSettle();
        final stackedPayment = tester.getRect(panel('Payment mix'));
        final stackedService = tester.getRect(panel('Orders by service'));
        expect(stackedService.top, greaterThan(stackedPayment.bottom));
        expect(stackedService.width, stackedPayment.width);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
