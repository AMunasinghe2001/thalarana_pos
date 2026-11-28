import 'package:flutter/material.dart';
import 'package:blue_thermal_printer/blue_thermal_printer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/core/security/admin_pin_verifier.dart';
import 'package:thalarana_pos/core/widgets/admin_passcode_dialog.dart';
import 'package:thalarana_pos/features/accounts/presentation/finance_entry_dialog.dart';
import 'package:thalarana_pos/features/orders/presentation/order_detail_dialog.dart';
import 'package:thalarana_pos/features/printer/data/printer_service.dart';
import 'package:thalarana_pos/features/printer/presentation/printer_setup_dialog.dart';
import 'package:thalarana_pos/features/accounts/data/accounts_repository.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/accounts/presentation/accounts_page.dart';
import 'package:thalarana_pos/features/accounts/presentation/daily_summary_page.dart';
import 'package:thalarana_pos/features/inventory/data/inventory_repository.dart';
import 'package:thalarana_pos/features/inventory/presentation/inventory_page.dart';
import 'package:thalarana_pos/features/orders/presentation/order_history_page.dart';
import 'package:thalarana_pos/features/pos/data/models/menu_models.dart';
import 'package:thalarana_pos/features/pos/data/repositories/menu_repository.dart';
import 'daily_summary_test.dart' as daily;
import 'order_history_test.dart' as history;
import 'tablet_layout_test.dart' as tablet;

class FakeAccounts extends AccountsRepository {
  FakeAccounts(super.client);
  @override
  Future<BusinessReport> fetch(ReportRange range) async =>
      BusinessReport.fromJson({
        'sales_cents': 123456789,
        'income_cents': 50000,
        'expense_cents': 70000,
        'discount_cents': 5000,
        'order_count': 250,
        'entry_count': 1,
        'entries': [
          {
            'id': 'entry',
            'entry_date': '2026-11-18',
            'entry_type': 'expense',
            'amount_cents': 70000,
            'category': 'Monthly electricity and telephone bill',
            'note': 'Restaurant utilities',
            'voided_at': null,
          },
        ],
        'order_types': [
          {'label': 'takeaway', 'count': 250, 'amount_cents': 123456789},
        ],
        'payments': [
          {'label': 'cash', 'count': 250, 'amount_cents': 123456789},
        ],
        'trend': [
          {
            'date': '2026-11-18',
            'sales_cents': 123456789,
            'income_cents': 50000,
            'expense_cents': 70000,
          },
        ],
      });
}

class FakeInventory extends InventoryRepository {
  FakeInventory(super.client);
  @override
  Future<List<MenuItem>> fetchItems() async => [tablet.item];
}

class FakeMenu extends MenuRepository {
  FakeMenu(super.client);
  @override
  Future<List<Category>> fetchCategories() async => tablet.categories;
}

class FakePrinters extends PrinterService {
  @override
  Future<List<BluetoothDevice>> pairedDevices() async => List.generate(
    12,
    (i) =>
        BluetoothDevice('Xprinter restaurant counter number $i', 'printer-$i'),
  );
}

void main() {
  for (final kind in ['income', 'expense', 'pin', 'receipt', 'printer']) {
    testWidgets(
      '$kind popup supports landscape keyboard and portrait rotation',
      (tester) async {
        tablet.viewport(tester, const Size(960, 600), keyboard: 280);
        addTearDown(() => tablet.resetViewport(tester));
        final client = await tester.runAsync(
          () async => SupabaseClient('https://example.supabase.co', 'test-key'),
        );
        await tester.pumpWidget(
          tablet.app(
            Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () {
                    if (kind == 'printer') {
                      showPrinterSetupDialog(context, FakePrinters());
                    } else {
                      showDialog<void>(
                        context: context,
                        builder: (_) => switch (kind) {
                          'pin' => AdminPasscodeDialog(
                            verifier: AdminPinVerifier(
                              pinProvider: () => '0421',
                            ),
                          ),
                          'receipt' => OrderDetailDialog(
                            orderId: 'order-id',
                            repository: history.FakeHistoryRepository(client!),
                          ),
                          _ => FinanceEntryDialog(
                            repository: FakeAccounts(client!),
                            type: kind,
                            categories: const [
                              FinanceCategory(
                                id: 'category',
                                type: 'expense',
                                name: 'Stock purchases',
                              ),
                            ],
                            onSaved: () {},
                          ),
                        },
                      );
                    }
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (kind == 'pin') await tester.enterText(find.byType(TextField), '04');
        tablet.viewport(tester, const Size(600, 960), keyboard: 280);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (kind == 'pin') {
          expect(
            tester.widget<TextField>(find.byType(TextField)).controller!.text,
            '04',
          );
        }
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() => client!.dispose());
      },
    );
  }
  for (final size in [
    const Size(600, 960),
    const Size(960, 600),
    const Size(1024, 600),
    const Size(800, 1280),
    const Size(1280, 800),
  ]) {
    for (final page in ['accounts', 'cash', 'history']) {
      testWidgets(
        '$page supports tablet $size, larger text, keyboard and rotation',
        (tester) async {
          tablet.viewport(tester, size);
          addTearDown(() => tablet.resetViewport(tester));
          final client = await tester.runAsync(
            () async =>
                SupabaseClient('https://example.supabase.co', 'test-key'),
          );
          final home = switch (page) {
            'accounts' => AccountsPage(repository: FakeAccounts(client!)),
            'cash' => DailySummaryPage(
              repository: daily.FakeDailyRepository(client!),
            ),
            _ => OrderHistoryPage(
              repository: history.FakeHistoryRepository(client!),
            ),
          };
          await tester.pumpWidget(tablet.app(home));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          tablet.viewport(tester, size, keyboard: 280);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          // Exercise content below the filters as well, not only the first frame.
          final target = page == 'accounts'
              ? find.text('Void')
              : page == 'history'
              ? find.text('Order #42')
              : find.text('Order breakdown');
          await tester.scrollUntilVisible(
            target,
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          tablet.viewport(tester, Size(size.height, size.width));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          await tester.runAsync(() => client.dispose());
        },
      );
    }
  }

  for (final form in ['New item', 'New category', 'Add stock']) {
    testWidgets(
      '$form form stays usable with keyboard and preserves typed data on rotation',
      (tester) async {
        tablet.viewport(tester, const Size(960, 600));
        addTearDown(() => tablet.resetViewport(tester));
        final client = await tester.runAsync(
          () async => SupabaseClient('https://example.supabase.co', 'test-key'),
        );
        await tester.pumpWidget(
          tablet.app(
            InventoryPage(
              repository: FakeInventory(client!),
              menuRepository: FakeMenu(client),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(form),
          150,
          scrollable: find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(form));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (form == 'Add stock') {
          expect(find.textContaining('Current selling price:'), findsOneWidget);
          expect(find.text('New selling price (optional)'), findsOneWidget);
        }
        final field = find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextFormField),
            )
            .first;
        await tester.enterText(
          field,
          form == 'Add stock' ? '25' : 'Family Meal',
        );
        tablet.viewport(tester, const Size(960, 600), keyboard: 280);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        tablet.viewport(tester, const Size(600, 960), keyboard: 280);
        await tester.pumpAndSettle();
        expect(
          find.text(form == 'Add stock' ? '25' : 'Family Meal'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() => client.dispose());
      },
    );
  }
}
