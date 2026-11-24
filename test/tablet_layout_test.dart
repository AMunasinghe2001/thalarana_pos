import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/core/widgets/category_icon_picker.dart';
import 'package:thalarana_pos/core/widgets/pos_date_picker.dart';
import 'package:thalarana_pos/features/inventory/presentation/inventory_workspace.dart';
import 'package:thalarana_pos/features/pos/data/models/menu_models.dart';
import 'package:thalarana_pos/features/pos/presentation/bloc/cart_cubit.dart';
import 'package:thalarana_pos/features/pos/presentation/widgets/discount_dialog.dart';
import 'package:thalarana_pos/features/pos/presentation/widgets/pos_workspace.dart';

const categories = [
  Category(id: 'food', name: 'Rice, Koththu & Special Meals'),
];
const item = MenuItem(
  id: 'rice',
  categoryId: 'food',
  name: 'Special Family Chicken Cheese Fried Rice with Extra Portions',
  price: 1890,
  stockQuantity: 50,
);

Widget workspace(
  CartState cart, {
  String search = '',
  ValueChanged<String>? onSearch,
}) => PosWorkspace(
  categories: categories,
  items: const [item],
  cart: cart,
  loading: false,
  busy: false,
  categoryId: null,
  search: search,
  payment: 'transfer',
  onCategory: (_) {},
  onSearch: onSearch ?? (_) {},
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
  onAdmin: () {},
  onCashDrawer: () {},
);

void viewport(WidgetTester tester, Size size, {double keyboard = 0}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
  tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
  tester.view.padding = FakeViewPadding(top: 24, bottom: keyboard > 0 ? 0 : 24);
}

void resetViewport(WidgetTester tester) {
  tester.view.resetPhysicalSize();
  tester.view.resetDevicePixelRatio();
  tester.view.resetViewInsets();
  tester.view.resetViewPadding();
  tester.view.resetPadding();
}

Widget app(Widget home, {double scale = 1.3}) => MaterialApp(
  theme: AppTheme.pos,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: SafeArea(top: false, child: child!),
  ),
  home: home,
);

void main() {
  testWidgets(
    'narrow POS actions omit Inventory and keep refresh beside printer',
    (tester) async {
      viewport(tester, const Size(480, 800));
      addTearDown(() => resetViewport(tester));
      await tester.pumpWidget(app(workspace(CartState())));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('POS actions'));
      await tester.pumpAndSettle();
      expect(find.text('Inventory'), findsNothing);
      expect(find.text('Admin'), findsOneWidget);
      expect(
        tester.getRect(find.text('Refresh menu')).top,
        lessThan(tester.getRect(find.text('Printer setup')).top),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'empty bill and inventory loading/error fit short keyboard viewports',
    (tester) async {
      addTearDown(() => resetViewport(tester));
      for (final size in [const Size(960, 600), const Size(600, 480)]) {
        viewport(tester, size, keyboard: 280);
        await tester.pumpWidget(app(workspace(CartState())));
        await tester.pumpAndSettle();
        if (size.width < 950) {
          await tester.tap(find.text('Bill (0)'));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
        for (final loading in [false, true]) {
          await tester.pumpWidget(
            app(
              InventoryWorkspace(
                items: const [],
                categories: categories,
                loading: loading,
                error: loading
                    ? null
                    : 'Could not load inventory. Check your connection.',
                onRefresh: () {},
                onNewItem: () {},
                onNewCategory: () {},
                onAddStock: (_) {},
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  for (final size in [
    const Size(600, 960),
    const Size(960, 600),
    const Size(800, 1280),
    const Size(1280, 800),
    const Size(1024, 600),
    const Size(600, 480),
  ]) {
    for (final keyboard in [0.0, 280.0]) {
      testWidgets('tablet POS $size keyboard $keyboard keeps bill reachable', (
        tester,
      ) async {
        viewport(tester, size, keyboard: keyboard);
        addTearDown(() => resetViewport(tester));
        final cart = CartState(
          lines: {item.id: (item: item, quantity: 12)},
          discountCents: 10000,
        );
        await tester.pumpWidget(app(workspace(cart)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (size.width < 950) {
          await tester.tap(find.text('Bill (1)'));
          await tester.pumpAndSettle();
        }
        final checkout = find.widgetWithText(
          FilledButton,
          'Place & print bill',
        );
        await tester.ensureVisible(checkout);
        await tester.pumpAndSettle();
        expect(checkout.hitTestable(), findsOneWidget);
        expect(tester.widget<FilledButton>(checkout).onPressed, isNotNull);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'tablet inventory $size keyboard $keyboard scrolls filters and stock',
        (tester) async {
          viewport(tester, size, keyboard: keyboard);
          addTearDown(() => resetViewport(tester));
          var stockAdded = false;
          await tester.pumpWidget(
            app(
              InventoryWorkspace(
                items: const [item],
                categories: categories,
                loading: false,
                onRefresh: () {},
                onNewItem: () {},
                onNewCategory: () {},
                onManageCategories: () {},
                onAddStock: (_) => stockAdded = true,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.scrollUntilVisible(
            find.text('Add stock'),
            160,
            scrollable: find
                .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Add stock'));
          expect(stockAdded, isTrue);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('POS keeps cart and search while rotating repeatedly', (
    tester,
  ) async {
    viewport(tester, const Size(1280, 800));
    addTearDown(() => resetViewport(tester));
    var search = '';
    final cart = CartState(
      lines: {item.id: (item: item, quantity: 2)},
      discountCents: 1000,
    );
    await tester.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, update) => workspace(
            cart,
            search: search,
            onSearch: (value) => update(() => search = value),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField), 'Special');
    for (final size in [
      const Size(800, 1280),
      const Size(1280, 800),
      const Size(600, 960),
    ]) {
      viewport(tester, size);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Special'), findsOneWidget);
      expect(search, 'Special');
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.text('Bill (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Rs. 3770.00'), findsOneWidget);
  });

  for (final kind in ['discount', 'calendar', 'icons']) {
    testWidgets('$kind dialog fits a landscape tablet keyboard and rotation', (
      tester,
    ) async {
      viewport(tester, const Size(960, 600), keyboard: 280);
      addTearDown(() => resetViewport(tester));
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => switch (kind) {
                    'discount' => const DiscountDialog(
                      subtotalCents: 10000,
                      discountCents: 0,
                    ),
                    'calendar' => PosDatePickerDialog(
                      initialDate: DateTime(2026, 11, 18),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2027),
                      currentDate: DateTime(2026, 11, 18),
                    ),
                    _ => AlertDialog(
                      title: const Text('Category icon'),
                      content: SizedBox(
                        width: 560,
                        child: SingleChildScrollView(
                          child: CategoryIconPicker(
                            value: 'food',
                            onChanged: (_) {},
                          ),
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  },
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      viewport(tester, const Size(600, 960), keyboard: 280);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
