import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/features/accounts/data/accounts_repository.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/admin/presentation/admin_dashboard.dart';
import 'package:thalarana_pos/features/admin/presentation/admin_home_page.dart';

class LedgerRepository extends AccountsRepository {
  LedgerRepository(super.client);
  final entries = <Map<String, dynamic>>[
    {
      'id': 'utilities',
      'entry_date': BusinessDate.iso(BusinessDate.today()),
      'entry_type': 'expense',
      'amount_cents': 20000,
      'category': 'Utilities',
      'note': '',
      'voided_at': null,
    },
  ];
  int reads = 0, voids = 0;
  bool failAdd = false;
  final requests = <String>[];
  @override
  Future<BusinessReport> fetch(ReportRange range) async {
    reads++;
    final rows = entries.where((row) {
      final date = BusinessDate.date(
        DateTime.parse(row['entry_date'] as String),
      );
      return !date.isBefore(range.start) && !date.isAfter(range.end);
    }).toList();
    int sum(String type) => rows
        .where((row) => row['entry_type'] == type && row['voided_at'] == null)
        .fold(0, (sum, row) => sum + (row['amount_cents'] as int));
    return BusinessReport.fromJson({
      'sales_cents': 100000,
      'income_cents': sum('income'),
      'expense_cents': sum('expense'),
      'discount_cents': 0,
      'order_count': 2,
      'entry_count': rows.length,
      'entries': rows,
      'order_types': [
        {'label': 'takeaway', 'count': 2, 'amount_cents': 100000},
      ],
      'payments': [
        {'label': 'cash', 'count': 2, 'amount_cents': 100000},
      ],
      'incomes': [
        if (sum('income') > 0)
          {
            'label': 'Delivery rebate',
            'count': 1,
            'amount_cents': sum('income'),
          },
      ],
      'expenses': [
        if (sum('expense') > 0)
          {'label': 'Utilities', 'count': 1, 'amount_cents': sum('expense')},
      ],
      'trend': [
        {
          'date': BusinessDate.iso(BusinessDate.today()),
          'order_count': 2,
          'sales_cents': 100000,
          'income_cents': sum('income'),
          'expense_cents': sum('expense'),
        },
      ],
    });
  }

  @override
  Future<List<FinanceCategory>> fetchCategories(String type) async => [
    FinanceCategory(
      id: 'cat-$type',
      type: type,
      name: type == 'income' ? 'Delivery rebate' : 'Transport',
    ),
  ];

  @override
  Future<void> add({
    required String requestId,
    required DateTime date,
    required String type,
    required int cents,
    required String category,
    required String note,
  }) async {
    requests.add(requestId);
    if (failAdd) throw StateError('offline');
    entries.add({
      'id': requestId,
      'entry_date': BusinessDate.iso(date),
      'entry_type': type,
      'amount_cents': cents,
      'category': category,
      'note': note,
      'voided_at': null,
    });
  }

  @override
  Future<void> addWithPaymentMethod({
    required String requestId,
    required DateTime date,
    required String type,
    required int cents,
    required String category,
    required String note,
    required String paymentMethod,
  }) => add(
    requestId: requestId,
    date: date,
    type: type,
    cents: cents,
    category: category,
    note: note,
  );

  @override
  Future<void> voidEntry(String id) async {
    voids++;
    entries.firstWhere((entry) => entry['id'] == id)['voided_at'] =
        DateTime.now().toIso8601String();
  }
}

Future<void> navigate(WidgetTester tester, String label) async {
  final button = find.widgetWithText(TextButton, label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> fillEntry(
  WidgetTester tester,
  String amount,
  String category,
) async {
  final fields = find.descendant(
    of: find.byType(AlertDialog),
    matching: find.byType(TextFormField),
  );
  await tester.enterText(fields.at(0), amount);
  await tester.tap(find.byType(DropdownButtonFormField<String>).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(category).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'persistent admin sidebar, income save and audited void update dashboard totals',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = (await tester.runAsync(
        () async => SupabaseClient('https://example.supabase.co', 'test-key'),
      ))!;
      final repository = LedgerRepository(client);
      await tester.pumpWidget(
        MaterialApp(home: AdminHomePage(repository: repository)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rs. 800.00'), findsOneWidget);
      await navigate(tester, 'Income & Expenses');
      expect(find.text('ADMIN WORKSPACE'), findsOneWidget);
      expect(find.text('Net sales'), findsNothing);
      expect(find.text('Income & expense history'), findsOneWidget);
      expect(find.text('Income & expense analysis'), findsOneWidget);
      expect(find.text('Movement over time'), findsOneWidget);
      expect(find.text('Expenses by category'), findsOneWidget);
      final historyPanel = find
          .ancestor(
            of: find.text('Income & expense history'),
            matching: find.byType(DashboardPanel),
          )
          .first;
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Other income'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Other income'));
      await tester.pumpAndSettle();
      await fillEntry(tester, '50.00', 'Delivery rebate');
      await tester.tap(find.text('Save entry'));
      await tester.pumpAndSettle();
      expect(repository.entries.length, 2);
      expect(repository.entries.last['amount_cents'], 5000);
      final search = find.byType(TextFormField);
      await tester.ensureVisible(search);
      await tester.pumpAndSettle();
      await tester.enterText(search, 'Delivery');
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: historyPanel, matching: find.text('Utilities')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: historyPanel,
          matching: find.text('Delivery rebate'),
        ),
        findsOneWidget,
      );
      final reads = repository.reads;
      tester.view.physicalSize = const Size(800, 1280);
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(search).initialValue, 'Delivery');
      expect(repository.reads, reads);
      await tester.enterText(search, '');
      await tester.pumpAndSettle();
      final expenses = find.widgetWithText(ChoiceChip, 'Expenses');
      await tester.ensureVisible(expenses);
      await tester.pumpAndSettle();
      await tester.tap(expenses);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: historyPanel,
          matching: find.text('Delivery rebate'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: historyPanel, matching: find.text('Utilities')),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(ChoiceChip, 'All entries'));
      await tester.pumpAndSettle();
      await navigate(tester, 'Dashboard');
      expect(find.text('Rs. 850.00'), findsOneWidget);
      expect(find.text('Total income'), findsOneWidget);
      expect(find.text('Custom range'), findsOneWidget);
      await navigate(tester, 'Income & Expenses');
      final row = find
          .ancestor(
            of: find.descendant(
              of: historyPanel,
              matching: find.text('Delivery rebate'),
            ),
            matching: find.byType(Row),
          )
          .first;
      final voidButton = find.descendant(
        of: row,
        matching: find.widgetWithText(TextButton, 'Void'),
      );
      await tester.ensureVisible(voidButton);
      await tester.pumpAndSettle();
      await tester.tap(voidButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repository.voids, 0);
      await tester.tap(voidButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Void entry'));
      await tester.pumpAndSettle();
      expect(repository.voids, 1);
      expect(repository.entries.length, 2);
      expect(find.text('Delivery rebate'), findsOneWidget);
      expect(find.textContaining('Voided'), findsOneWidget);
      await navigate(tester, 'Dashboard');
      expect(find.text('Rs. 800.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => client.dispose());
    },
  );

  testWidgets(
    'failed finance save retains form and retry id without changing totals',
    (tester) async {
      final client = (await tester.runAsync(
        () async => SupabaseClient('https://example.supabase.co', 'test-key'),
      ))!;
      final repository = LedgerRepository(client)..failAdd = true;
      await tester.pumpWidget(
        MaterialApp(
          home: AdminHomePage(repository: repository, initialFinance: true),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Add expense'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add expense'));
      await tester.pumpAndSettle();
      await fillEntry(tester, '20.00', 'Transport');
      final reads = repository.reads;
      await tester.tap(find.text('Save entry'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(repository.entries.length, 1);
      expect(repository.reads, reads);
      repository.failAdd = false;
      await tester.tap(find.text('Save entry'));
      await tester.pumpAndSettle();
      expect(repository.requests[0], repository.requests[1]);
      expect(repository.entries.length, 2);
      expect(repository.reads, reads + 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => client.dispose());
    },
  );
}
