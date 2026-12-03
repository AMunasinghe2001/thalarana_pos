import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/features/orders/data/order_history_repository.dart';
import 'package:thalarana_pos/features/orders/presentation/order_correction_page.dart';
import 'package:thalarana_pos/features/orders/presentation/order_detail_dialog.dart';
import 'package:thalarana_pos/features/pos/data/models/menu_models.dart';
import 'package:thalarana_pos/features/pos/data/repositories/menu_repository.dart';
import 'package:thalarana_pos/features/pos/data/repositories/order_repository.dart';
import 'package:thalarana_pos/features/pos/presentation/bloc/cart_cubit.dart';
import 'package:thalarana_pos/features/printer/data/printer_service.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';

class TestMenuRepository extends MenuRepository {
  TestMenuRepository(super.client);
  @override
  Future<List<Category>> fetchCategories() async => const [
    Category(id: 'food', name: 'Meals'),
  ];
  @override
  Future<List<MenuItem>> fetchAvailableItems() async => const [
    MenuItem(id: 'rice', categoryId: 'food', name: 'Rice', price: 350),
    MenuItem(id: 'koththu', categoryId: 'food', name: 'Koththu', price: 550),
  ];
}

class TestOrderRepository extends OrderRepository {
  TestOrderRepository(super.client);
  String? correctedId;
  List<CheckoutLine>? correctedLines;
  int? correctedDiscount;
  int? correctedTender;
  @override
  Future<int> correctIssuedOrder(
    String orderId,
    List<CheckoutLine> lines,
    String paymentMethod, {
    required String orderType,
    required int discountCents,
    int? cashReceivedCents,
  }) async {
    correctedId = orderId;
    correctedLines = lines;
    correctedDiscount = discountCents;
    correctedTender = cashReceivedCents;
    return 2395;
  }
}

class TestHistoryRepository extends OrderHistoryRepository {
  TestHistoryRepository(super.client, this.orders);
  final TestOrderRepository orders;
  @override
  Future<OrderReceipt> receipt({String? id, int? number}) async =>
      correctionReceipt(
        corrected: orders.correctedId != null,
        cashReceivedCents: orders.correctedTender,
      );
}

class TestPrinter extends PrinterService {
  TestPrinter({this.connected = true});
  final bool connected;
  int prints = 0;
  OrderReceipt? printedReceipt;
  @override
  Future<bool> get isConnected async => connected;
  @override
  Future<void> printOrderReceipt(
    OrderReceipt receipt, {
    bool printKot = true,
  }) async {
    prints++;
    printedReceipt = receipt;
  }
}

OrderReceipt correctionReceipt({
  bool corrected = false,
  int? cashReceivedCents,
}) => OrderReceipt.fromJson({
  'id': 'older-order',
  'order_number': 2395,
  'created_at': '2026-11-18T01:00:00Z',
  'order_type': 'takeaway',
  'payment_method': 'cash',
  'total_cents': corrected ? 55000 : 35000,
  'discount_cents': 0,
  'cash_received_cents': corrected ? cashReceivedCents : 35000,
  'lines': [
    {
      'item_id': corrected ? 'koththu' : 'rice',
      'name': corrected ? 'Koththu' : 'Rice',
      'quantity': 1,
      'unit_price_cents': corrected ? 55000 : 35000,
      'subtotal_cents': corrected ? 55000 : 35000,
      'name_is_snapshot': true,
    },
  ],
});

Future<void> enterCorrectionCash(WidgetTester tester) async {
  expect(find.text('Cash received'), findsOneWidget);
  await tester.enterText(find.byType(TextFormField).last, '600');
  await tester.pumpAndSettle();
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('correction cart counts original tracked stock while editing', () {
    final cart = CartCubit();
    const item = MenuItem(
      id: 'drink',
      categoryId: 'drinks',
      name: 'Soda',
      price: 200,
      stockQuantity: 4,
    );
    cart.loadCorrection(
      {'drink': (item: item, quantity: 6)},
      orderType: OrderType.takeaway,
      discountCents: 0,
    );
    for (var i = 0; i < 4; i++) {
      expect(cart.add(item), isTrue);
    }
    expect(cart.add(item), isFalse);
    expect(cart.state.lines['drink']!.quantity, 10);
    cart.close();
  });
  testWidgets(
    'admin can replace an older receipt line without a new checkout',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = (await tester.runAsync(
        () async => SupabaseClient('https://example.supabase.co', 'test-key'),
      ))!;
      final menu = TestMenuRepository(client);
      final orders = TestOrderRepository(client);
      final receipt = correctionReceipt();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.push<OrderCorrectionOutcome>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => OrderCorrectionPage(
                      receipt: receipt,
                      menuRepository: menu,
                      orderRepository: orders,
                      receiptRepository: TestHistoryRepository(client, orders),
                    ),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Correct bill'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove item'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Koththu').first);
      await tester.pumpAndSettle();
      expect(find.text('Rs. 550.00'), findsWidgets);
      await tester.ensureVisible(find.text('Save corrected bill'));
      await tester.tap(find.text('Save corrected bill'));
      await tester.pumpAndSettle();
      expect(find.text('Correct receipt #2395?'), findsOneWidget);
      expect(
        tester.widget<AlertDialog>(find.byType(AlertDialog)).backgroundColor,
        PosPalette.of(tester.element(find.byType(AlertDialog))).panel,
      );
      await tester.tap(find.text('Save only'));
      await tester.pumpAndSettle();
      await enterCorrectionCash(tester);
      expect(orders.correctedId, 'older-order');
      expect(orders.correctedLines, hasLength(1));
      expect(orders.correctedLines!.single.itemId, 'koththu');
      expect(orders.correctedLines!.single.unitPrice, 550);
      expect(orders.correctedDiscount, 0);
    },
  );
  testWidgets('history detail requires PIN and refreshes corrected receipt', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = (await tester.runAsync(
      () async => SupabaseClient('https://example.supabase.co', 'test-key'),
    ))!;
    final orders = TestOrderRepository(client);
    final history = TestHistoryRepository(client, orders);
    var refreshed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OrderDetailDialog(
            orderId: 'older-order',
            repository: history,
            menuRepository: TestMenuRepository(client),
            orderRepository: orders,
            onCorrected: () => refreshed++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Correct order'));
    await tester.pumpAndSettle();
    expect(find.text('Admin access'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '1234');
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('Correct bill'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Koththu').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save corrected bill'));
    await tester.tap(find.text('Save corrected bill'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save only'));
    await tester.pumpAndSettle();
    await enterCorrectionCash(tester);
    expect(refreshed, 1);
    expect(find.text('Rs. 550.00'), findsWidgets);
    expect(find.text('Correct bill'), findsNothing);
  });
  testWidgets('portrait correction uses the POS menu and bill tabs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = (await tester.runAsync(
      () async => SupabaseClient('https://example.supabase.co', 'test-key'),
    ))!;
    await tester.pumpWidget(
      MaterialApp(
        home: OrderCorrectionPage(
          receipt: correctionReceipt(),
          menuRepository: TestMenuRepository(client),
          orderRepository: TestOrderRepository(client),
          receiptRepository: TestHistoryRepository(
            client,
            TestOrderRepository(client),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Menu'), findsWidgets);
    await tester.tap(find.text('Koththu').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bill (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Correcting bill #2395'), findsOneWidget);
    expect(find.text('Save corrected bill'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Save & print uses the updated saved receipt once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = (await tester.runAsync(
      () async => SupabaseClient('https://example.supabase.co', 'test-key'),
    ))!;
    final orders = TestOrderRepository(client);
    final history = TestHistoryRepository(client, orders);
    final printer = TestPrinter();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push<OrderCorrectionOutcome>(
                context,
                MaterialPageRoute(
                  builder: (_) => OrderCorrectionPage(
                    receipt: correctionReceipt(),
                    menuRepository: TestMenuRepository(client),
                    orderRepository: orders,
                    receiptRepository: history,
                    printer: printer,
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Koththu').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save corrected bill'));
    await tester.tap(find.text('Save corrected bill'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save & print'));
    await tester.pumpAndSettle();
    await enterCorrectionCash(tester);
    expect(orders.correctedId, 'older-order');
    expect(printer.prints, 1);
    expect(printer.printedReceipt!.lines.single.name, 'Koththu');
  });
  testWidgets('disconnected printer does not undo the corrected bill', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = (await tester.runAsync(
      () async => SupabaseClient('https://example.supabase.co', 'test-key'),
    ))!;
    final orders = TestOrderRepository(client);
    final printer = TestPrinter(connected: false);
    final history = TestHistoryRepository(client, orders);
    OrderCorrectionOutcome? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await Navigator.push<OrderCorrectionOutcome>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => OrderCorrectionPage(
                        receipt: correctionReceipt(),
                        menuRepository: TestMenuRepository(client),
                        orderRepository: orders,
                        receiptRepository: history,
                        printer: printer,
                      ),
                    ),
                  ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Koththu').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save corrected bill'));
    await tester.tap(find.text('Save corrected bill'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save & print'));
    await tester.pumpAndSettle();
    await enterCorrectionCash(tester);
    expect(orders.correctedId, 'older-order');
    expect(printer.prints, 0);
    expect(result!.message, contains('No printer is connected'));
  });
  testWidgets(
    'leaving a correction uses themed confirmation and returns to POS',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = (await tester.runAsync(
        () async => SupabaseClient('https://example.supabase.co', 'test-key'),
      ))!;
      final orders = TestOrderRepository(client);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      body: OrderDetailDialog(
                        orderId: 'older-order',
                        repository: TestHistoryRepository(client, orders),
                        menuRepository: TestMenuRepository(client),
                        orderRepository: orders,
                      ),
                    ),
                  ),
                ),
                child: const Text('POS dashboard'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('POS dashboard'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Correct order'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '1234');
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back to POS'));
      await tester.pumpAndSettle();
      expect(find.text('Leave this correction?'), findsOneWidget);
      expect(
        tester.widget<AlertDialog>(find.byType(AlertDialog)).backgroundColor,
        PosPalette.of(tester.element(find.byType(AlertDialog))).panel,
      );
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Leave this correction?'), findsOneWidget);
      await tester.tap(find.text('Return to POS'));
      await tester.pumpAndSettle();
      expect(find.text('POS dashboard'), findsOneWidget);
      expect(find.text('Receipt #2395'), findsNothing);
      await tester.tap(find.text('POS dashboard'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Correct order'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '1234');
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove item'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Koththu').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save corrected bill'));
      await tester.tap(find.text('Save corrected bill'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save only'));
      await tester.pumpAndSettle();
      await enterCorrectionCash(tester);
      expect(orders.correctedLines?.single.itemId, 'koththu');
      expect(find.text('POS dashboard'), findsOneWidget);
      expect(find.text('Receipt #2395'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('confirmation fits a short tablet window with larger text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = (await tester.runAsync(
      () async => SupabaseClient('https://example.supabase.co', 'test-key'),
    ))!;
    final orders = TestOrderRepository(client);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: OrderCorrectionPage(
          receipt: correctionReceipt(),
          menuRepository: TestMenuRepository(client),
          orderRepository: orders,
          receiptRepository: TestHistoryRepository(client, orders),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Bill (1)'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Save corrected bill'));
    await tester.tap(find.text('Save corrected bill'));
    await tester.pumpAndSettle();
    expect(find.text('Save & print'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
