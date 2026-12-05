import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:thalarana_pos/core/data/app_data_sync.dart';
import 'package:thalarana_pos/core/widgets/pos_date_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/core/presentation/business_time.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/orders/data/order_history_repository.dart';
import 'package:thalarana_pos/features/orders/presentation/order_history_cubit.dart';
import 'package:thalarana_pos/features/orders/presentation/order_history_page.dart';
import 'package:thalarana_pos/features/orders/presentation/order_detail_dialog.dart';
import 'package:thalarana_pos/features/pos/data/repositories/unpaid_bill_repository.dart';
import 'package:thalarana_pos/features/printer/data/printer_service.dart';
import 'package:thalarana_pos/features/printer/data/receipt_settings.dart';

Map<String, dynamic> header(String id) => {
  'id': id,
  'order_number': 42,
  'created_at': '2026-11-17T20:00:00Z',
  'order_type': 'takeaway',
  'payment_method': 'cash',
  'total_cents': 100000,
  'discount_cents': 5000,
};
Map<String, dynamic> receiptData({bool legacy = false}) => {
  ...header('order-id'),
  'lines': [
    {
      'name': 'Water original',
      'quantity': 2,
      'unit_price_cents': 10000,
      'subtotal_cents': 20000,
      'name_is_snapshot': !legacy,
    },
    {
      'name': 'Rice original',
      'quantity': 1,
      'unit_price_cents': 85000,
      'subtotal_cents': 85000,
      'name_is_snapshot': !legacy,
    },
  ],
};

class FakeHistoryRepository extends OrderHistoryRepository {
  FakeHistoryRepository(super.client);
  final filters = <HistoryFilter>[];
  int details = 0;
  @override
  Future<UnpaidBillsSummary> unpaidSummary() async => const UnpaidBillsSummary(
    count: 0,
    totalCents: 0,
    oldestDate: null,
    oldestAgeDays: 0,
    over30DaysCount: 0,
  );
  @override
  Future<HistoryPage> fetch(HistoryFilter filter, {PastOrder? before}) async {
    filters.add(filter);
    return HistoryPage.fromJson({
      'orders': [header('order-id')],
      'has_more': false,
    });
  }

  @override
  Future<OrderReceipt> receipt({String? id, int? number}) async {
    details++;
    return OrderReceipt.fromJson(receiptData());
  }
}

class DelayedHistoryRepository extends OrderHistoryRepository {
  DelayedHistoryRepository(super.client);
  final requests = <Completer<HistoryPage>>[];
  @override
  Future<HistoryPage> fetch(HistoryFilter filter, {PastOrder? before}) {
    final p = Completer<HistoryPage>();
    requests.add(p);
    return p.future;
  }
}

class CapturingPrinter extends PrinterService {
  int writes = 0;
  List<ReceiptLine> capturedLines = [];
  DateTime? capturedDate;
  double? capturedTotal, capturedDiscount;
  @override
  Future<void> printReceipt({
    required int orderNumber,
    required DateTime dateTime,
    required List<ReceiptLine> lines,
    required double total,
    String orderType = 'takeaway',
    double discount = 0,
    String paymentMethod = 'cash',
    double? subtotal,
    String? orderLabel,
    double? cashReceived,
    ReceiptSettings? receiptSettings,
    bool printKotAlso = true,
  }) async {
    writes++;
    capturedLines = lines;
    capturedDate = dateTime;
    capturedTotal = total;
    capturedDiscount = discount;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  testWidgets('order status chips are exclusive and drive repository filters', (
    tester,
  ) async {
    final client = (await tester.runAsync(
      () async => SupabaseClient('https://example.supabase.co', 'test-key'),
    ))!;
    final repository = FakeHistoryRepository(client);
    await tester.pumpWidget(
      MaterialApp(home: OrderHistoryPage(repository: repository)),
    );
    await tester.pumpAndSettle();
    expect(find.text('All orders'), findsOneWidget);
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('Unpaid'), findsOneWidget);
    expect(find.text('Unpaid only'), findsNothing);
    await tester.tap(find.text('Paid'));
    await tester.pumpAndSettle();
    expect(repository.filters.last.paidOnly, isTrue);
    expect(repository.filters.last.unpaidOnly, isFalse);
    await tester.tap(find.text('Unpaid'));
    await tester.pumpAndSettle();
    expect(repository.filters.last.paidOnly, isFalse);
    expect(repository.filters.last.unpaidOnly, isTrue);
    expect(repository.filters.last.allUnpaidDates, isFalse);
    await tester.tap(find.text('All orders'));
    await tester.pumpAndSettle();
    expect(repository.filters.last.paidOnly, isFalse);
    expect(repository.filters.last.unpaidOnly, isFalse);
    expect(repository.filters.last.allUnpaidDates, isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => client.dispose());
  });
  test(
    'background history refresh keeps loaded orders without a loader',
    () async {
      final client = SupabaseClient('https://example.supabase.co', 'test-key');
      final repository = DelayedHistoryRepository(client);
      final cubit = OrderHistoryCubit(repository);
      final first = cubit.load();
      repository.requests.first.complete(
        HistoryPage.fromJson({
          'orders': [header('order-id')],
          'has_more': false,
        }),
      );
      await first;
      final refresh = cubit.load(null, true);
      expect(cubit.state.loading, isFalse);
      expect(cubit.state.orders.single.id, 'order-id');
      repository.requests.last.complete(
        HistoryPage.fromJson({
          'orders': [header('new-order')],
          'has_more': false,
        }),
      );
      await refresh;
      expect(cubit.state.orders.single.id, 'new-order');
      await cubit.close();
      await client.dispose();
    },
  );
  testWidgets('history reloads automatically after an order changes', (
    tester,
  ) async {
    final client = (await tester.runAsync(
      () async => SupabaseClient('https://example.supabase.co', 'test-key'),
    ))!;
    final repository = FakeHistoryRepository(client);
    await tester.pumpWidget(
      MaterialApp(home: OrderHistoryPage(repository: repository)),
    );
    await tester.pumpAndSettle();
    final before = repository.filters.length;
    AppDataSync.changed({AppDataArea.orders, AppDataArea.menu});
    await tester.pumpAndSettle();
    expect(repository.filters.length, before + 1);
  });
  testWidgets(
    'history period controls match overview and preserve the search',
    (tester) async {
      final client = (await tester.runAsync(
        () async => SupabaseClient('https://example.supabase.co', 'test-key'),
      ))!;
      final repository = FakeHistoryRepository(client);
      await tester.pumpWidget(
        MaterialApp(home: OrderHistoryPage(repository: repository)),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'party');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      final today = BusinessDate.today();
      await tester.tap(find.text('This week'));
      await tester.pumpAndSettle();
      expect(
        repository.filters.last.range.start,
        ReportRange.forPeriod(ReportPeriod.week, today).start,
      );
      expect(repository.filters.last.range.end, today);
      await tester.tap(find.text('This month'));
      await tester.pumpAndSettle();
      expect(
        repository.filters.last.range.start,
        DateTime.utc(today.year, today.month),
      );
      expect(find.text('Choose date'), findsOneWidget);
      await tester.tap(find.byTooltip('Previous period'));
      await tester.pumpAndSettle();
      expect(
        repository.filters.last.range.start,
        DateTime.utc(today.year, today.month - 1),
      );
      expect(repository.filters.last.search, 'party');
      await tester.tap(find.byTooltip('Next period'));
      await tester.pumpAndSettle();
      expect(
        repository.filters.last.range.start,
        DateTime.utc(today.year, today.month),
      );
      await tester.tap(find.text('This year'));
      await tester.pumpAndSettle();
      expect(repository.filters.last.range.end, today);
      await tester.tap(find.text('Choose date'));
      await tester.pumpAndSettle();
      expect(find.byType(PosDatePickerDialog), findsOneWidget);
      expect(
        tester
            .widget<PosDatePickerDialog>(find.byType(PosDatePickerDialog))
            .lastDate,
        DateUtils.dateOnly(today),
      );
      Navigator.of(tester.element(find.byType(PosDatePickerDialog))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom range'));
      await tester.pumpAndSettle();
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
      final rangePicker = tester.widget<DateRangePickerDialog>(
        find.byType(DateRangePickerDialog),
      );
      expect(
        rangePicker.lastDate,
        DateUtils.dateOnly(BusinessDate.calendarEnd),
      );
      expect(
        rangePicker.selectableDayPredicate!(
          today.add(const Duration(days: 1)),
          null,
          null,
        ),
        isFalse,
      );
      expect(rangePicker.initialDateRange!.end, DateUtils.dateOnly(today));
      Navigator.of(tester.element(find.byType(DateRangePickerDialog))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      expect(repository.filters.last.range.start, today);
      expect(repository.filters.last.range.end, today);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => client.dispose());
    },
  );
  test(
    'receipt validates saved lines; incomplete data cannot be reprinted',
    () {
      final receipt = OrderReceipt.fromJson(receiptData());
      expect(receipt.canReprint, isTrue);
      expect(receipt.subtotalCents, 105000);
      expect(
        OrderReceipt.fromJson({...receiptData(), 'lines': []}).canReprint,
        isFalse,
      );
      expect(
        OrderReceipt.fromJson({...receiptData(), 'total_cents': 1}).canReprint,
        isFalse,
      );
      expect(
        OrderReceipt.fromJson(receiptData(legacy: true)).hasLegacyNames,
        isTrue,
      );
      expect(sriLankaDateTime(receipt.order.createdAt), '2026-11-18 01:30');
    },
  );
  test(
    'reprint passes historical names, quantities, prices, discount and original timestamp',
    () async {
      final printer = CapturingPrinter();
      final receipt = OrderReceipt.fromJson(receiptData());
      await printer.printOrderReceipt(receipt);
      expect(printer.writes, 1);
      expect(printer.capturedLines.map((l) => l.name), [
        'Water original',
        'Rice original',
      ]);
      expect(printer.capturedLines.first.quantity, 2);
      expect(printer.capturedLines.first.unitPrice, 100);
      expect(printer.capturedTotal, 1000);
      expect(printer.capturedDiscount, 50);
      expect(printer.capturedDate, receipt.order.createdAt);
      await expectLater(
        printer.printOrderReceipt(
          OrderReceipt.fromJson({...receiptData(), 'lines': []}),
        ),
        throwsStateError,
      );
      expect(printer.writes, 1);
    },
  );
  test(
    'receipt formatter is deterministic for an original and duplicate bill',
    () async {
      final printer = PrinterService();
      final receipt = OrderReceipt.fromJson(receiptData());
      Future<List<int>> build() => printer.buildReceiptBytes(
        orderNumber: receipt.order.number,
        dateTime: receipt.order.createdAt,
        lines: receipt.lines
            .map(
              (l) => ReceiptLine(
                l.name,
                l.quantity,
                l.unitCents / 100,
                storedSubtotal: l.subtotalCents / 100,
              ),
            )
            .toList(),
        total: 1000,
        discount: 50,
        subtotal: 1050,
        orderType: 'takeaway',
        paymentMethod: 'cash',
      );
      expect(await build(), orderedEquals(await build()));
    },
  );
  test('cash receipt prints restaurant name, tender and change', () async {
    final bytes = await PrinterService().buildReceiptBytes(
      orderNumber: 42,
      dateTime: DateTime.utc(2026, 11, 24),
      lines: const [ReceiptLine('Chicken Koththu', 1, 850)],
      total: 850,
      cashReceived: 1000,
    );
    final output = latin1.decode(bytes);
    expect(output, contains('Thal Arana Restaurant'));
    expect(output, contains('Cash received'));
    expect(output, contains('1000.00'));
    expect(output, contains('Change'));
    expect(output, contains('150.00'));
    expect(output, contains('Thank you, come again!'));
  });
  test(
    'pagination cannot append results after the date/search filter changes',
    () async {
      final client = SupabaseClient('https://example.supabase.co', 'test-key');
      final repository = DelayedHistoryRepository(client);
      final cubit = OrderHistoryCubit(repository);
      final initial = cubit.load();
      repository.requests[0].complete(
        HistoryPage.fromJson({
          'orders': [header('first')],
          'has_more': true,
        }),
      );
      await initial;
      final more = cubit.more();
      final reload = cubit.load(
        HistoryFilter(
          range: ReportRange.forPeriod(
            ReportPeriod.day,
            DateTime.utc(2026, 11, 17),
          ),
          search: 'party',
        ),
      );
      repository.requests[2].complete(
        HistoryPage.fromJson({
          'orders': [header('new')],
          'has_more': false,
        }),
      );
      await reload;
      repository.requests[1].complete(
        HistoryPage.fromJson({
          'orders': [header('stale')],
          'has_more': false,
        }),
      );
      await more;
      expect(cubit.state.orders.single.id, 'new');
      await cubit.close();
      await client.dispose();
    },
  );
  for (final width in [480.0, 800.0, 1280.0]) {
    testWidgets('history fits $width, applies search and opens saved receipt', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = (await tester.runAsync(
        () async => SupabaseClient('https://example.supabase.co', 'test-key'),
      ))!;
      final repository = FakeHistoryRepository(client);
      await tester.pumpWidget(
        MaterialApp(home: OrderHistoryPage(repository: repository)),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'party');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(repository.filters.last.search, 'party');
      await tester.tap(find.text('Order #42'));
      await tester.pumpAndSettle();
      expect(find.text('Receipt #42'), findsOneWidget);
      expect(find.text('Water original'), findsOneWidget);
      expect(repository.details, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => client.dispose());
    });
  }
  testWidgets('receipt reprint uses fetched data without saving another order', (
    tester,
  ) async {
    final client = (await tester.runAsync(
      () async => SupabaseClient('https://example.supabase.co', 'test-key'),
    ))!;
    final repository = FakeHistoryRepository(client);
    final printer = CapturingPrinter();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.pos,
        home: Scaffold(
          body: OrderDetailDialog(
            orderId: 'order-id',
            repository: repository,
            printer: printer,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reprint Receipt'));
    await tester.pumpAndSettle();
    expect(printer.writes, 1);
    expect(repository.details, 1);
    expect(
      find.text(
        'Receipt and kitchen token sent to printer. No sale or stock was changed.',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => client.dispose());
  });
}
