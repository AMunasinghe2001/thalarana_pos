import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/accounts/data/daily_summary_repository.dart';
import 'package:thalarana_pos/features/accounts/presentation/daily_summary_cubit.dart';
import 'package:thalarana_pos/features/accounts/presentation/daily_summary_dashboard.dart';
import 'package:thalarana_pos/features/accounts/presentation/daily_summary_page.dart';

DailySalesSummary sample(DateTime date, {bool empty = false}) {
  final amounts = empty ? [0, 0, 0, 0] : [10050, 20000, 5000, 2500];
  List<Map<String, dynamic>> rows(List<String> keys) => [
    for (var i = 0; i < keys.length; i++)
      {
        'label': keys[i],
        'order_count': empty ? 0 : 1,
        'amount_cents': amounts[i],
      },
  ];
  return DailySalesSummary.fromJson({
    'business_date': BusinessDate.iso(date),
    'timezone': 'Asia/Colombo',
    'grand_total_cents': empty ? 0 : 37550,
    'order_count': empty ? 0 : 4,
    'payments': rows(['cash', 'card', 'transfer', 'other']),
    'order_types': rows(['takeaway', 'dining', 'party', 'other']),
  });
}

class FakeDailyRepository extends DailySummaryRepository {
  FakeDailyRepository(super.client);
  final requests = <DateTime>[];
  @override
  Future<DailySalesSummary> fetch(DateTime date) async {
    requests.add(date);
    return sample(date);
  }
}

class DelayedDailyRepository extends DailySummaryRepository {
  DelayedDailyRepository(super.client);
  final pending = <Completer<DailySalesSummary>>[];
  @override
  Future<DailySalesSummary> fetch(DateTime date) {
    final p = Completer<DailySalesSummary>();
    pending.add(p);
    return p.future;
  }
}

void main() {
  test('background daily refresh keeps summary without a loader', () async {
    final client = SupabaseClient('https://example.supabase.co', 'test-key');
    final repository = DelayedDailyRepository(client);
    final cubit = DailySummaryCubit(repository);
    final first = cubit.load();
    repository.pending.first.complete(sample(BusinessDate.today()));
    await first;
    final previous = cubit.state.summary;
    final refresh = cubit.load(null, true);
    expect(cubit.state.loading, isFalse);
    expect(cubit.state.summary, same(previous));
    repository.pending.last.complete(sample(BusinessDate.today(), empty: true));
    await refresh;
    expect(cubit.state.summary!.orderCount, 0);
    await cubit.close();
    await client.dispose();
  });
  test('both breakdowns reconcile and missing methods default to zero', () {
    final summary = sample(DateTime.utc(2026, 11, 18));
    expect(
      summary.payments.fold<int>(0, (s, m) => s + m.cents),
      summary.totalCents,
    );
    expect(
      summary.orderTypes.fold<int>(0, (s, m) => s + m.orderCount),
      summary.orderCount,
    );
    expect(summary.payment('missing').cents, 0);
  });
  test('out-of-order daily requests cannot show stale sales', () async {
    final client = SupabaseClient('https://example.supabase.co', 'test-key');
    final repository = DelayedDailyRepository(client);
    final cubit = DailySummaryCubit(repository);
    final first = cubit.load(DateTime.utc(2026, 11, 17));
    final second = cubit.load(DateTime.utc(2026, 11, 18));
    repository.pending[1].complete(sample(DateTime.utc(2026, 11, 18)));
    await second;
    repository.pending[0].complete(sample(DateTime.utc(2026, 11, 17)));
    await first;
    expect(BusinessDate.iso(cubit.state.summary!.date), '2026-11-18');
    await cubit.close();
    await client.dispose();
  });
  for (final width in [480.0, 800.0, 1280.0]) {
    testWidgets('daily summary fits $width with complete metrics', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.pos,
          home: Scaffold(
            body: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: DailySummaryDashboard(
                  summary: sample(DateTime.utc(2026, 11, 18)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rs. 375.50'), findsOneWidget);
      expect(find.text('Cash sales'), findsOneWidget);
      expect(find.text('Card sales'), findsOneWidget);
      await tester.ensureVisible(find.text('Party'));
      expect(find.text('Party'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('previous day and Today reload the business date', (
    tester,
  ) async {
    final client = (await tester.runAsync(
      () async => SupabaseClient('https://example.supabase.co', 'test-key'),
    ))!;
    final repository = FakeDailyRepository(client);
    await tester.pumpWidget(
      MaterialApp(home: DailySummaryPage(repository: repository)),
    );
    await tester.pumpAndSettle();
    final today = BusinessDate.today();
    expect(repository.requests.last, today);
    await tester.tap(find.byTooltip('Previous day'));
    await tester.pumpAndSettle();
    expect(repository.requests.last, today.subtract(const Duration(days: 1)));
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(repository.requests.last, today);
    expect(find.text('Sales & Accounts'), findsNothing);
    expect(find.text('DAILY SALES SUMMARY'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => client.dispose());
  });
  testWidgets('empty day shows a zero sales message', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.pos,
        home: Scaffold(
          body: SingleChildScrollView(
            child: DailySummaryDashboard(
              summary: sample(DateTime.utc(2026), empty: true),
            ),
          ),
        ),
      ),
    );
    expect(find.text('No completed orders for this day.'), findsOneWidget);
    expect(find.text('0 completed orders'), findsOneWidget);
  });
}
