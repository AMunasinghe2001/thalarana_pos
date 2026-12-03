import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thalarana_pos/features/pos/data/models/menu_models.dart';
import 'package:thalarana_pos/features/pos/presentation/bloc/cart_cubit.dart';
import 'package:thalarana_pos/features/pos/presentation/widgets/pos_workspace.dart';
import 'package:thalarana_pos/features/pos/presentation/widgets/discount_dialog.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';

void main() {
  test('POS appearance choice persists and reloads', () async {
    SharedPreferences.setMockInitialValues({});
    await AppThemeMode.load();
    expect(AppThemeMode.selected.value, ThemeMode.dark);
    await AppThemeMode.set(ThemeMode.dark);
    AppThemeMode.selected.value = ThemeMode.system;
    await AppThemeMode.load();
    expect(AppThemeMode.selected.value, ThemeMode.dark);
    await AppThemeMode.set(ThemeMode.system);
  });
  const item = MenuItem(
    id: 'rice',
    categoryId: 'food',
    name: 'Chicken Fried Rice',
    price: 850,
  );
  for (final theme in [AppTheme.light, AppTheme.pos]) {
    testWidgets(
      'wide categories rail toggles without losing menu in ${theme.brightness}',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var visible = true;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: StatefulBuilder(
              builder: (context, setState) => PosWorkspace(
                categories: const [Category(id: 'food', name: 'Rice')],
                items: const [item],
                cart: CartState(),
                loading: false,
                busy: false,
                categoryId: null,
                categoriesVisible: visible,
                onToggleCategories: () => setState(() => visible = !visible),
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
                onCheckout: () {},
                onPrinter: () {},
                onRefresh: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('CATEGORIES'), findsOneWidget);
        final openWidth = tester.getSize(find.byType(TextField).first).width;
        await tester.tap(find.byTooltip('Hide categories'));
        await tester.pumpAndSettle();
        expect(find.text('CATEGORIES'), findsNothing);
        expect(find.text('Chicken Fried Rice'), findsOneWidget);
        expect(
          tester.getSize(find.byType(TextField).first).width,
          greaterThan(openWidth + 150),
        );
        await tester.tap(find.byTooltip('Show categories'));
        await tester.pumpAndSettle();
        expect(find.text('CATEGORIES'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final theme in [AppTheme.light, AppTheme.pos]) {
    for (final size in [
      const Size(320, 568),
      const Size(600, 960),
      const Size(900, 600),
      const Size(1024, 768),
    ]) {
      testWidgets('POS ${theme.brightness} fits $size', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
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
              onCheckout: () {},
              onPrinter: () {},
              onRefresh: () {},
              onAdmin: () {},
              onCashDrawer: () {},
              onPendingOrders: () {},
              onUnpaidBills: () {},
              lowStockCount: 1,
              onLowStockAlerts: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byTooltip('Appearance'), findsOneWidget);
        if (size.width < 950) {
          await tester.tap(find.text('Bill (1)'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      });
    }
  }
  for (final size in [
    const Size(1584, 892),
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
      var placed = 0;
      var placedAndPrinted = 0;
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
            onSaveUnpaidOrder: () => placed++,
            onCheckout: () => placed++,
            onCheckoutAndPrint: () => placedAndPrinted++,
            onPrinter: () => printerOpened++,
            onRefresh: () => refreshed++,
            onCashDrawer: () => cashDrawerOpened++,
            onAdmin: () => adminOpened++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        size.width >= 1200
            ? find.text('Cash Drawer')
            : find.byTooltip('Cash Drawer'),
      );
      await tester.tap(
        size.width >= 1200 ? find.text('Admin') : find.byTooltip('Admin'),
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
      if (size.width >= 1280) {
        final place = tester.getRect(
          find.ancestor(
            of: find.text('Place order (pay later)'),
            matching: find.byType(OutlinedButton),
          ),
        );
        final print = tester.getRect(
          find.ancestor(
            of: find.text('Pay & print bill'),
            matching: find.byType(FilledButton),
          ),
        );
        expect(place.top, print.top);
        expect(place.bottom, lessThan(size.height));
        expect(print.bottom, lessThan(size.height));
      }
      await tester.ensureVisible(find.text('Place order (pay later)'));
      await tester.tap(find.text('Place order (pay later)'));
      await tester.tap(find.text('Pay & print bill'));
      expect(placed, 1);
      expect(placedAndPrinted, 1);
    });
  }

  testWidgets('empty bill actions stay visible without scrolling', (
    tester,
  ) async {
    const size = Size(1584, 892);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: PosWorkspace(
          categories: const [Category(id: 'food', name: 'Rice')],
          items: const [item],
          cart: CartState(),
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
          onCheckout: () {},
          onCheckoutAndPrint: () {},
          onPrinter: () {},
          onRefresh: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final place = find.ancestor(
      of: find.text('Place order (pay later)'),
      matching: find.byType(OutlinedButton),
    );
    final print = find.ancestor(
      of: find.text('Pay & print bill'),
      matching: find.byType(FilledButton),
    );
    expect(tester.getRect(place).top, tester.getRect(print).top);
    expect(tester.getRect(place).bottom, lessThan(size.height));
    expect(tester.getRect(print).bottom, lessThan(size.height));
    expect(tester.widget<OutlinedButton>(place).onPressed, isNull);
    expect(tester.widget<FilledButton>(print).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('issued bill stays visible until admin correction or new order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var requestedPin = 0;
    var saved = 0;
    var printed = 0;
    var kotPrinted = 0;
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
        onPrintIssuedBill: () => printed++,
        onPrintIssuedKot: () => kotPrinted++,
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
    await tester.ensureVisible(find.text('Print bill'));
    await tester.tap(find.text('Print bill'));
    await tester.ensureVisible(find.text('Print KOT'));
    await tester.tap(find.text('Print KOT'));
    expect(printed, 1);
    expect(kotPrinted, 1);
    expect(saved, 0);
    await tester.tap(find.text('Admin PIN · Correct bill'));
    expect(requestedPin, 1);
    expect(saved, 0);
    await tester.pumpWidget(page(true));
    await tester.pumpAndSettle();
    expect(find.text('Correcting bill #42'), findsOneWidget);
    await tester.ensureVisible(find.text('Save corrected bill'));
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
      expect(Theme.of(dialogContext).brightness, Brightness.light);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '10');
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(result, 1001);
    },
  );
}
