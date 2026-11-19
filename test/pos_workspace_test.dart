import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/pos/data/models/menu_models.dart';
import 'package:thalarana_pos/features/pos/presentation/bloc/cart_cubit.dart';
import 'package:thalarana_pos/features/pos/presentation/widgets/pos_workspace.dart';
import 'package:thalarana_pos/features/pos/presentation/widgets/discount_dialog.dart';

void main() {
  const item = MenuItem(
    id: 'rice',
    categoryId: 'food',
    name: 'Chicken Fried Rice',
    price: 850,
  );
  for (final size in [
    const Size(1280, 800),
    const Size(1024, 600),
    const Size(800, 1280),
  ]) {
    testWidgets('workspace fits $size and exposes item selection', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var added = 0;
      var cashDrawerOpened = 0;
      var adminOpened = 0;
      var refreshed = 0;
      var printerOpened = 0;
      final state = CartState(
        lines: {'rice': (item: item, quantity: 1)},
        discountCents: 5000,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: PosWorkspace(
            categories: const [
              Category(id: 'food', name: 'Fried Rice', iconKey: 'coffee'),
            ],
            items: const [item],
            cart: state,
            loading: false,
            busy: false,
            categoryId: null,
            search: '',
            payment: 'cash',
            onCategory: (_) {},
            onSearch: (_) {},
            onAdd: (_) => added++,
            onDecrease: (_) {},
            onRemove: (_) {},
            onClear: () {},
            onDiscount: () {},
            onOrderType: (_) {},
            onPayment: (_) {},
            onCheckout: () {},
            onPrinter: () => printerOpened++,
            onRefresh: () => refreshed++,
            onCashDrawer: () => cashDrawerOpened++,
            onAdmin: () => adminOpened++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        size.width > 950
            ? find.text('Cash Drawer')
            : find.byTooltip('Cash Drawer'),
      );
      await tester.tap(
        size.width > 950 ? find.text('Admin') : find.byTooltip('Admin'),
      );
      expect(cashDrawerOpened, 1);
      expect(adminOpened, 1);
      expect(find.text('Reports'), findsNothing);
      expect(find.text('Inventory'), findsNothing);
      expect(find.byTooltip('Inventory'), findsNothing);
      final refresh = find.widgetWithIcon(IconButton, Icons.refresh);
      final printer = find.widgetWithIcon(IconButton, Icons.print_outlined);
      expect(tester.getRect(refresh).right, tester.getRect(printer).left);
      await tester.tap(refresh);
      await tester.tap(printer);
      expect(refreshed, 1);
      expect(printerOpened, 1);
      expect(find.byIcon(Icons.coffee_rounded), findsWidgets);
      await tester.tap(find.text('Chicken Fried Rice').first);
      expect(added, 1);
      if (size.width < 950) {
        await tester.tap(find.text('Bill (1)'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Rs. 800.00'), findsOneWidget);
      expect(find.byTooltip('Remove item'), findsOneWidget);
    });
  }

  testWidgets('issued bill stays visible until admin correction or new order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var requestedPin = 0;
    var saved = 0;
    Widget page(bool editing) => MaterialApp(
      home: PosWorkspace(
        categories: const [Category(id: 'food', name: 'Rice')],
        items: const [item],
        cart: CartState(lines: {'rice': (item: item, quantity: 1)}),
        loading: false,
        busy: false,
        categoryId: null,
        search: '',
        payment: 'cash',
        onCategory: (_) {},
        onSearch: (_) {},
        onAdd: (_) {},
        onDecrease: (_) {},
        onRemove: (_) {},
        onClear: () {},
        onDiscount: () {},
        onOrderType: (_) {},
        onPayment: (_) {},
        onCheckout: () => saved++,
        onPrinter: () {},
        onRefresh: () {},
        issuedNumber: 42,
        editingIssued: editing,
        onCorrectIssued: () => requestedPin++,
      ),
    );
    await tester.pumpWidget(page(false));
    await tester.pumpAndSettle();
    expect(find.text('Bill #42 issued'), findsOneWidget);
    final original = find.widgetWithText(FilledButton, 'Place order & print');
    expect(tester.widget<FilledButton>(original).onPressed, isNull);
    await tester.tap(find.text('Admin PIN · Correct bill'));
    expect(requestedPin, 1);
    expect(saved, 0);
    await tester.pumpWidget(page(true));
    await tester.pumpAndSettle();
    expect(find.text('Correcting bill #42'), findsOneWidget);
    await tester.tap(find.text('Save corrected bill'));
    expect(saved, 1);
  });

  testWidgets(
    'percentage discount rounds to cents and returns a fixed amount',
    (tester) async {
      int? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showDialog<int>(
                    context: context,
                    builder: (_) => const DiscountDialog(
                      subtotalCents: 10005,
                      discountCents: 0,
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final dialogContext = tester.element(find.byType(AlertDialog));
      expect(Theme.of(dialogContext).brightness, Brightness.dark);
      expect(
        Theme.of(dialogContext).colorScheme.primary,
        const Color(0xFF26C778),
      );
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '10');
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(result, 1001);
    },
  );
}
