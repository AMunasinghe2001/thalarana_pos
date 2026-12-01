import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/features/accounts/data/accounts_repository.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/accounts/presentation/accounts_cubit.dart';

Map<String, dynamic> fixture({int sales = 100000, int expense = 40000}) => {
  'sales_cents': sales,
  'discount_cents': 5000,
  'income_cents': 10000,
  'expense_cents': expense,
  'order_count': 2,
  'entry_count': 0,
  'entries': <dynamic>[],
  'order_types': <dynamic>[],
  'payments': <dynamic>[],
  'trend': <dynamic>[],
};

class DelayedRepository extends AccountsRepository {
  DelayedRepository(super.client);
  final requests = <Completer<BusinessReport>>[];
  @override
  Future<BusinessReport> fetch(ReportRange range) {
    final request = Completer<BusinessReport>();
    requests.add(request);
    return request.future;
  }
}

void main() {
  test('Sri Lanka reporting date crosses UTC midnight correctly', () {
    expect(
      BusinessDate.iso(
        BusinessDate.today(DateTime.parse('2026-11-17T20:00:00Z')),
      ),
      '2026-11-18',
    );
    expect(
      BusinessDate.iso(
        BusinessDate.today(DateTime.parse('2026-11-17T18:29:59Z')),
      ),
      '2026-11-17',
    );
  });
  test('calendar weeks, leap months and years have inclusive boundaries', () {
    final week = ReportRange.forPeriod(
      ReportPeriod.week,
      DateTime.utc(2026, 11, 22),
    );
    expect(BusinessDate.iso(week.start), '2026-11-16');
    expect(BusinessDate.iso(week.end), '2026-11-22');
    final month = ReportRange.forPeriod(
      ReportPeriod.month,
      DateTime.utc(2024, 2, 15),
    );
    expect(BusinessDate.iso(month.end), '2024-02-29');
    final year = ReportRange.forPeriod(
      ReportPeriod.year,
      DateTime.utc(2026, 7),
    );
    expect(BusinessDate.iso(year.start), '2026-01-01');
    expect(BusinessDate.iso(year.end), '2026-12-31');
    expect(year.bucket, 'month');
    expect(
      () => ReportRange(DateTime.utc(2026), DateTime.utc(2025)),
      throwsArgumentError,
    );
  });
  test('money parser is exact and refuses invalid amounts', () {
    expect(parseMoneyCents('100.05'), 10005);
    expect(parseMoneyCents('0.1'), 10);
    expect(parseMoneyCents('100.999'), isNull);
    expect(parseMoneyCents('NaN'), isNull);
    expect(parseMoneyCents('-12'), isNull);
    expect(parseMoneyCents('99999999999'), isNull);
    expect(money(-10005), '-Rs. 100.05');
  });
  test(
    'net sales already includes discounts and other income is counted once',
    () {
      final report = BusinessReport.fromJson(fixture());
      expect(report.net, 70000);
      expect(report.averageBill, 50000);
      expect(report.grossSalesBeforeDiscount - report.discount, report.sales);
      expect(BusinessReport.fromJson(fixture(expense: 200000)).net, -90000);
    },
  );
  test('expense ranking parses category totals in database order', () {
    final data = fixture()
      ..['incomes'] = [
        {'label': 'Delivery rebate', 'count': 2, 'amount_cents': 10000},
      ]
      ..['expenses'] = [
        {'label': 'Supplier payment', 'count': 3, 'amount_cents': 30000},
        {'label': 'Electricity', 'count': 1, 'amount_cents': 10000},
      ];
    final report = BusinessReport.fromJson(data);
    expect(report.incomes.single.label, 'Delivery rebate');
    expect(report.incomes.single.count, 2);
    expect(report.expenses.map((row) => row.label), [
      'Supplier payment',
      'Electricity',
    ]);
    expect(report.expenses.first.count, 3);
    expect(report.expenses.first.amountCents, 30000);
  });
  test('stale responses cannot replace a newer date range', () async {
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test-public-key',
    );
    final repository = DelayedRepository(client);
    final cubit = AccountsCubit(repository);
    final first = cubit.load(
      ReportRange.forPeriod(ReportPeriod.day, DateTime.utc(2026, 11, 17)),
    );
    final second = cubit.load(
      ReportRange.forPeriod(ReportPeriod.day, DateTime.utc(2026, 11, 18)),
    );
    repository.requests[1].complete(
      BusinessReport.fromJson(fixture(sales: 200000)),
    );
    await second;
    repository.requests[0].complete(
      BusinessReport.fromJson(fixture(sales: 100000)),
    );
    await first;
    expect(cubit.state.report!.sales, 200000);
    expect(BusinessDate.iso(cubit.state.range.start), '2026-11-18');
    await cubit.close();
    await client.dispose();
  });
}
