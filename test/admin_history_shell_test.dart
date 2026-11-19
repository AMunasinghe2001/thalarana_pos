import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/features/admin/presentation/admin_home_page.dart';
import 'package:thalarana_pos/features/orders/presentation/order_detail_dialog.dart';
import 'package:thalarana_pos/features/orders/presentation/order_history_page.dart';
import 'admin_home_test.dart' as dashboard;
import 'order_history_test.dart' as history;

Future<void> navigate(WidgetTester tester, String label) async {
  final button = find.widgetWithText(TextButton, label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'history stays in admin shell and retains filters across sections and rotation',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = (await tester.runAsync(
        () async => SupabaseClient('https://example.supabase.co', 'test-key'),
      ))!;
      final repository = history.FakeHistoryRepository(client);
      await tester.pumpWidget(
        MaterialApp(
          home: AdminHomePage(
            reportLoader: (_) async => dashboard.sample(),
            historyRepository: repository,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(repository.filters, isEmpty);
      await navigate(tester, 'Order History');
      expect(find.text('ADMIN · ORDER HISTORY'), findsOneWidget);
      expect(find.text('ADMIN WORKSPACE'), findsOneWidget);
      expect(find.byType(Scaffold), findsOneWidget);
      expect(find.byType(OrderHistoryPage), findsOneWidget);
      await tester.tap(find.text('This month'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'party');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All types'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Party'));
      await tester.pumpAndSettle();
      final filter = repository.filters.last;
      final requests = repository.filters.length;
      await navigate(tester, 'Dashboard');
      expect(find.text('ADMIN DASHBOARD'), findsOneWidget);
      await navigate(tester, 'Income & Expenses');
      expect(find.text('ADMIN · INCOME & EXPENSES'), findsOneWidget);
      await navigate(tester, 'Order History');
      expect(repository.filters.length, requests + 1);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'party',
      );
      expect(find.text('Party'), findsOneWidget);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'This month'))
            .selected,
        isTrue,
      );
      tester.view.physicalSize = const Size(800, 1280);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextButton, 'Dashboard'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'party',
      );
      expect(repository.filters.length, requests + 1);
      await tester.tap(find.byTooltip('Refresh orders'));
      await tester.pumpAndSettle();
      expect(repository.filters.length, requests + 2);
      expect(repository.filters.last.search, filter.search);
      expect(repository.filters.last.type, filter.type);
      expect(repository.filters.last.range.start, filter.range.start);
      await tester.scrollUntilVisible(
        find.text('Order #42'),
        150,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Order #42'));
      await tester.pumpAndSettle();
      expect(find.byType(OrderDetailDialog), findsOneWidget);
      expect(find.text('Water original'), findsOneWidget);
      expect(repository.details, 1);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('ADMIN · ORDER HISTORY'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => client.dispose());
    },
  );

  for (final size in [const Size(960, 600), const Size(600, 960)]) {
    testWidgets(
      'embedded history $size keeps navigation usable with keyboard',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        final client = (await tester.runAsync(
          () async => SupabaseClient('https://example.supabase.co', 'test-key'),
        ))!;
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(1.3)),
              child: child!,
            ),
            home: AdminHomePage(
              reportLoader: (_) async => dashboard.sample(),
              historyRepository: history.FakeHistoryRepository(client),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await navigate(tester, 'Order History');
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);
        await tester.pumpAndSettle();
        final nav = find.widgetWithText(TextButton, 'Dashboard');
        await tester.ensureVisible(nav);
        await tester.pumpAndSettle();
        expect(nav.hitTestable(), findsOneWidget);
        expect(find.byType(Scaffold), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Order #42'),
          150,
          scrollable: find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Order #42').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await navigate(tester, 'Dashboard');
        expect(find.text('ADMIN DASHBOARD'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() => client.dispose());
      },
    );
  }
}
