import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/inventory/presentation/inventory_workspace.dart';
import 'package:thalarana_pos/features/pos/data/models/menu_models.dart';

void main() {
  testWidgets('compact inventory opens category form and edit action', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var newCategoryOpens = 0;
    Category? editedCategory;
    await tester.pumpWidget(
      MaterialApp(
        home: InventoryWorkspace(
          items: const [],
          categories: const [Category(id: 'food', name: 'Rice')],
          loading: false,
          onRefresh: () {},
          onNewItem: () {},
          onNewCategory: () => newCategoryOpens++,
          onEditCategory: (category) => editedCategory = category,
          onAddStock: (_) {},
        ),
      ),
    );
    await tester.tap(find.text('New category').first);
    expect(newCategoryOpens, 1);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Rice'));
    await tester.pump();
    await tester.tap(find.byTooltip('Edit selected category'));
    expect(editedCategory?.id, 'food');
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(1280, 800),
    const Size(1024, 600),
    const Size(800, 1280),
  ]) {
    testWidgets(
      'inventory fits $size, filters stock and invokes receipt action',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        MenuItem? selected;
        MenuItem? edited;
        await tester.pumpWidget(
          MaterialApp(
            home: InventoryWorkspace(
              items: const [
                MenuItem(
                  id: 'rice',
                  categoryId: 'food',
                  name: 'Chicken Rice',
                  price: 850,
                ),
                MenuItem(
                  id: 'cola',
                  categoryId: 'drinks',
                  name: 'Cola 400ml',
                  price: 200,
                  stockQuantity: 3,
                ),
                MenuItem(
                  id: 'coffee',
                  categoryId: 'drinks',
                  name: 'Iced Coffee',
                  price: 250,
                  stockQuantity: 0,
                ),
              ],
              categories: const [
                Category(id: 'food', name: 'Rice', iconKey: 'coffee'),
                Category(id: 'drinks', name: 'Beverages'),
              ],
              loading: false,
              onRefresh: () {},
              onNewItem: () {},
              onNewCategory: () {},
              onEditCategory: (_) {},
              onAddStock: (item) => selected = item,
              onEditItem: (item) => edited = item,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Chicken Rice'), findsOneWidget);
        if (size.width >= 950) {
          expect(find.byIcon(Icons.coffee_rounded), findsWidgets);
          final category = tester.widget<ListTile>(
            find.widgetWithText(ListTile, 'Rice'),
          );
          expect((category.trailing! as SizedBox).width, 64);
          expect(
            tester.getSize(find.byTooltip('Edit Rice')),
            const Size(40, 44),
          );
        }
        final riceRow = find
            .ancestor(of: find.text('Chicken Rice'), matching: find.byType(Row))
            .first;
        final riceButton = find.descendant(
          of: riceRow,
          matching: find.byType(FilledButton),
        );
        expect(tester.widget<FilledButton>(riceButton).onPressed, isNull);
        await tester.tap(find.byTooltip('Edit item').first);
        expect(edited?.id, 'rice');
        expect(tester.takeException(), isNull);
        final filter = find.widgetWithText(ChoiceChip, 'Low stock');
        await tester.ensureVisible(filter);
        await tester.tap(filter);
        await tester.pumpAndSettle();
        expect(find.text('Cola 400ml'), findsOneWidget);
        expect(find.text('Chicken Rice'), findsNothing);
        expect(find.text('Iced Coffee'), findsNothing);
        await tester.tap(find.text('Add stock'));
        expect(selected?.id, 'cola');
        final soldOutFilter = find.widgetWithText(ChoiceChip, 'Sold out');
        await tester.ensureVisible(soldOutFilter);
        await tester.tap(soldOutFilter);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add stock'));
        expect(selected?.id, 'coffee');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
