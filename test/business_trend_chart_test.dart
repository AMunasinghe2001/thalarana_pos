import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/admin/presentation/admin_dashboard.dart';
import 'package:thalarana_pos/features/admin/presentation/business_trend_chart.dart';
import 'admin_home_test.dart' as fixture;

TrendPoint point(
  String date,
  int sales,
  int income,
  int expense,
  int? orders,
) => TrendPoint.fromJson({
  'date': date,
  'sales_cents': sales,
  'income_cents': income,
  'expense_cents': expense,
  'order_count': ?orders,
});
List<TrendPoint> sample() => [
  point('2026-11-16', 10025, 2000, 5075, 3),
  point('2026-11-17', 20040, 3025, 18000, 10),
  point('2026-11-18', 15000, 0, 2500, 4),
];
Widget host(
  List<TrendPoint> points, {
  bool monthly = false,
  double scale = 1.3,
}) => MaterialApp(
  theme: AppTheme.pos,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: Scaffold(
    body: SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: DashboardPanel(
          child: BusinessTrendChart(points: points, monthly: monthly),
        ),
      ),
    ),
  ),
);
Finder get plot => find.byKey(const ValueKey('business-trend-plot'));
Finder detail(String value) => find.descendant(
  of: find.byKey(const ValueKey('chart-details')),
  matching: find.text(value),
);

void main() {
  testWidgets('chart reveal finishes and restarts only for changed data', (
    tester,
  ) async {
    await tester.pumpWidget(host(sample()));
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);

    // A refreshed list with identical values must not restart the reveal.
    await tester.pumpWidget(host(sample()));
    expect(tester.hasRunningAnimations, isFalse);

    final changed = sample();
    changed[1] = point('2026-11-17', 25040, 3025, 18000, 10);
    await tester.pumpWidget(host(changed));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion shows the chart without a running reveal', (
    tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: host(sample()),
      ),
    );
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.byKey(const ValueKey('business-trend-plot')), findsOneWidget);
  });

  test('legacy reports do not invent zero order counts', () {
    expect(point('2026-11-18', 0, 0, 0, null).orderCount, isNull);
    expect(point('2026-11-18', 0, 0, 0, 0).orderCount, 0);
  });

  for (final size in [
    const Size(1280, 800),
    const Size(800, 1280),
    const Size(960, 600),
    const Size(600, 480),
  ]) {
    testWidgets(
      'chart $size displays exact tapped values and bounded tooltip',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(host(sample()));
        await tester.pumpAndSettle();
        expect(find.text('11-16'), findsOneWidget);
        expect(find.text('11-18'), findsOneWidget);
        final rect = tester.getRect(plot);
        await tester.tapAt(rect.center);
        await tester.pumpAndSettle();
        expect(detail('2026-11-17'), findsOneWidget);
        expect(detail('Sales: Rs. 200.40'), findsOneWidget);
        expect(detail('Other income: Rs. 30.25'), findsOneWidget);
        expect(detail('Expenses: Rs. 180.00'), findsOneWidget);
        expect(detail('Orders: 10'), findsOneWidget);
        final tooltip = tester.getRect(
          find.byKey(const ValueKey('chart-details')),
        );
        expect(tooltip.left, greaterThanOrEqualTo(rect.left));
        expect(tooltip.right, lessThanOrEqualTo(rect.right));
        expect(tooltip.bottom, lessThanOrEqualTo(rect.bottom));
        expect(find.text('Amount (Rs.)'), findsOneWidget);
        expect(find.text('Orders · right axis'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'hover and point buttons select actual buckets; resize retains selection',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final points = sample();
      await tester.pumpWidget(host(points));
      await tester.pumpAndSettle();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      final rect = tester.getRect(plot);
      await mouse.moveTo(Offset(rect.right - 8, rect.center.dy));
      await tester.pumpAndSettle();
      expect(detail('Orders: 4'), findsOneWidget);
      await mouse.removePointer();
      tester.view.physicalSize = const Size(800, 1280);
      await tester.pumpAndSettle();
      expect(detail('Orders: 4'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Previous chart point'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous chart point'));
      await tester.pumpAndSettle();
      expect(detail('Orders: 10'), findsOneWidget);
      await tester.tap(find.byTooltip('Hide chart details'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chart-details')), findsNothing);
      await tester.tap(find.byTooltip('Next chart point'));
      await tester.pumpAndSettle();
      expect(detail('Orders: 3'), findsOneWidget);
      await tester.pumpWidget(host([point('2026-11-19', 0, 0, 0, 0)]));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chart-details')), findsNothing);
      await tester.tap(plot);
      await tester.pumpAndSettle();
      expect(detail('Orders: 0'), findsOneWidget);
      expect(detail('Sales: Rs. 0.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('monthly dates and missing order trend remain truthful', (
    tester,
  ) async {
    await tester.pumpWidget(
      host([point('2026-01-01', 50000, 1234, 10000, null)], monthly: true),
    );
    await tester.pumpAndSettle();
    expect(find.text('Jan\n2026'), findsOneWidget);
    expect(find.textContaining('Order counts are unavailable'), findsOneWidget);
    await tester.tap(plot);
    await tester.pumpAndSettle();
    expect(detail('January 2026'), findsOneWidget);
    expect(detail('Orders: Unavailable'), findsOneWidget);
    expect(detail('Other income: Rs. 12.34'), findsOneWidget);
    await tester.ensureVisible(find.text('View full details'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View full details'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Other income: Rs. 12.34'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('overview chart comes before the summary cards', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.pos,
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminDashboard(report: fixture.sample()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byType(BusinessTrendChart)).bottom,
      lessThan(tester.getRect(find.text('Net sales')).top),
    );
  });
}
