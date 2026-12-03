import 'package:flutter/material.dart';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/core/security/admin_pin_verifier.dart';
import 'package:thalarana_pos/core/widgets/admin_passcode_dialog.dart';
import 'package:thalarana_pos/features/admin/presentation/admin_home_page.dart';
import 'package:thalarana_pos/main.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';

BusinessReport sample({int sales = 125000, bool empty = false}) =>
    BusinessReport.fromJson({
      'sales_cents': empty ? 0 : sales,
      'discount_cents': 1000,
      'income_cents': empty ? 0 : 5000,
      'expense_cents': empty ? 0 : 40000,
      'order_count': empty ? 0 : 8,
      'entry_count': 0,
      'entries': [],
      'order_types': empty
          ? []
          : [
              {'label': 'takeaway', 'count': 8, 'amount_cents': sales},
            ],
      'payments': empty
          ? []
          : [
              {'label': 'cash', 'count': 5, 'amount_cents': 75000},
              {'label': 'card', 'count': 3, 'amount_cents': 50000},
            ],
      'expenses': empty
          ? []
          : [
              {'label': 'Rent', 'count': 1, 'amount_cents': 30000},
              {'label': 'Electricity', 'count': 2, 'amount_cents': 10000},
            ],
      'trend': empty
          ? []
          : [
              for (var i = 1; i <= 3; i++)
                {
                  'date': '2026-11-0$i',
                  'sales_cents': i == 1
                      ? sales ~/ 5
                      : i == 2
                      ? sales * 2 ~/ 5
                      : sales - sales ~/ 5 - sales * 2 ~/ 5,
                  'income_cents': i == 1 ? 5000 : 0,
                  'expense_cents': i == 3 ? 20000 : 10000,
                  'order_count': i == 1 ? 2 : 3,
                },
            ],
    });

Widget section(String name) => Scaffold(
  appBar: AppBar(title: Text('$name page')),
  body: const Text('Section content'),
);

AdminHomePage home() => AdminHomePage(
  reportLoader: (_) async => sample(),
  accountsBuilder: (_) => section('Accounts'),
  historyBuilder: (_) => section('History'),
  inventoryBuilder: (_) => section('Inventory'),
);

void main() {
  testWidgets('Admin appearance and navigation work on tablet and desktop', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    AppThemeMode.selected.value = ThemeMode.dark;
    addTearDown(() => AppThemeMode.selected.value = ThemeMode.dark);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ValueListenableBuilder<ThemeMode>(
        valueListenable: AppThemeMode.selected,
        builder: (_, mode, _) => MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.pos,
          themeMode: mode,
          home: home(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ADMIN WORKSPACE'), findsOneWidget);
    expect(
      Theme.of(tester.element(find.byTooltip('Appearance'))).brightness,
      Brightness.dark,
    );
    await tester.tap(find.byTooltip('Appearance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Light').last);
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byTooltip('Appearance'))).brightness,
      Brightness.light,
    );
    expect(find.text('ADMIN WORKSPACE'), findsOneWidget);
    await tester.tap(find.byTooltip('Hide navigation'));
    await tester.pumpAndSettle();
    expect(find.text('ADMIN WORKSPACE'), findsNothing);
    await tester.tap(find.byTooltip('Show navigation'));
    await tester.pumpAndSettle();
    expect(find.text('ADMIN WORKSPACE'), findsOneWidget);
    tester.view.physicalSize = const Size(800, 980);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Hide navigation'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('dashboard uses report totals and reloads selected periods', (
    tester,
  ) async {
    final ranges = <ReportRange>[];
    await tester.pumpWidget(
      MaterialApp(
        home: AdminHomePage(
          reportLoader: (range) async {
            ranges.add(range);
            return sample();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Rs. 1250.00'), findsNWidgets(2));
    expect(find.text('Rs. 900.00'), findsOneWidget);
    expect(find.text('Sales & orders overview'), findsOneWidget);
    await tester.ensureVisible(find.text('Highest expenses'));
    await tester.pumpAndSettle();
    expect(find.text('Rent'), findsOneWidget);
    expect(find.text('Electricity'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Rent')).dy,
      lessThan(tester.getTopLeft(find.text('Electricity')).dy),
    );
    expect(ranges.last.start, BusinessDate.today());
    await tester.ensureVisible(find.text('This month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('This month'));
    await tester.pumpAndSettle();
    expect(
      ranges.last.start,
      DateTime.utc(BusinessDate.today().year, BusinessDate.today().month),
    );
    await tester.ensureVisible(find.text('Today'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(ranges.last.start, BusinessDate.today());
    final count = ranges.length;
    await tester.tap(find.byTooltip('Refresh dashboard'));
    await tester.pumpAndSettle();
    expect(ranges.length, count + 1);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Today'))
          .selected,
      isTrue,
    );
    expect(ranges.length, count + 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'failed load is retryable and empty data shows zero without fake charts',
    (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: AdminHomePage(
            reportLoader: (_) async {
              if (calls++ == 0) throw StateError('offline');
              return sample(empty: true);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Net sales'), findsNothing);
      await tester.ensureVisible(find.text('Retry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Net sales'), findsOneWidget);
      await tester.ensureVisible(find.text('No activity in this period.'));
      expect(find.text('No activity in this period.'), findsOneWidget);
      expect(find.text('No completed sales.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('late dashboard requests cannot overwrite a new period', (
    tester,
  ) async {
    final requests = <Completer<BusinessReport>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: AdminHomePage(
          reportLoader: (_) {
            final request = Completer<BusinessReport>();
            requests.add(request);
            return request.future;
          },
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('This month'));
    await tester.pump();
    requests.last.complete(sample(sales: 250000));
    await tester.pumpAndSettle();
    expect(find.text('Rs. 2500.00'), findsNWidgets(2));
    requests.first.complete(sample());
    await tester.pumpAndSettle();
    expect(find.text('Rs. 2500.00'), findsNWidgets(2));
    expect(find.text('Rs. 1250.00'), findsNothing);
  });

  testWidgets('daily report is directly accessible and stays on one day', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ranges = <ReportRange>[];
    await tester.pumpWidget(
      MaterialApp(
        home: AdminHomePage(
          reportLoader: (range) async {
            ranges.add(range);
            return sample();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Daily report'));
    await tester.pumpAndSettle();
    final today = BusinessDate.today();
    expect(find.text('ADMIN · DAILY REPORT'), findsOneWidget);
    expect(find.text('Daily business report'), findsOneWidget);
    expect(find.text('Report business day'), findsOneWidget);
    expect(find.text('This week'), findsNothing);
    expect(ranges.last.start, today);
    expect(ranges.last.end, today);

    await tester.tap(find.byTooltip('Previous day'));
    await tester.pumpAndSettle();
    final yesterday = today.subtract(const Duration(days: 1));
    expect(ranges.last.start, yesterday);
    expect(ranges.last.end, yesterday);
    expect(find.text(BusinessDate.iso(yesterday)), findsOneWidget);
    expect(
      find.textContaining(BusinessDate.iso(yesterday)),
      findsAtLeastNWidgets(2),
    );

    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(ranges.last.start, today);
    expect(ranges.last.end, today);
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(1280, 800),
    const Size(800, 1280),
    const Size(960, 600),
    const Size(600, 480),
  ]) {
    testWidgets(
      'admin home fits $size and each section returns directly home',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(1.3)),
              child: child!,
            ),
            home: home(),
          ),
        );
        await tester.pumpAndSettle();
        for (final entry in {
          'Income & Expenses': 'Accounts',
          'Order History': 'History',
          'Inventory & Menu': 'Inventory',
        }.entries) {
          await tester.ensureVisible(find.text(entry.key));
          await tester.pumpAndSettle();
          await tester.tap(find.text(entry.key));
          await tester.pumpAndSettle();
          expect(find.text('${entry.value} page'), findsOneWidget);
          await tester.pageBack();
          await tester.pumpAndSettle();
          expect(find.text('ADMIN DASHBOARD'), findsOneWidget);
          expect(find.byType(AdminPasscodeDialog), findsNothing);
          expect(tester.takeException(), isNull);
        }
      },
    );
  }

  testWidgets(
    'PIN entry gates home, leaving returns to POS and re-entry asks again',
    (tester) async {
      final verifier = AdminPinVerifier(pinProvider: () => '0421');
      await tester.pumpWidget(
        ThalaranaPosApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () => openAdminProtectedPage(
                  context,
                  verifier: verifier,
                  builder: (_) => home(),
                ),
                child: const Text('Admin'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Admin'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminHomePage), findsNothing);
      await tester.enterText(find.byType(TextField), '0421');
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect(find.text('ADMIN DASHBOARD'), findsOneWidget);
      await tester.tap(find.byTooltip('Back to POS'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminHomePage), findsNothing);
      await tester.tap(find.text('Admin'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminPasscodeDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminHomePage), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
