import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/presentation/category_icons.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/core/widgets/category_icon_picker.dart';
import 'package:thalarana_pos/features/pos/data/models/menu_models.dart';

void main() {
  testWidgets(
    'picker shows whole card rows and wraps all filters inside its width',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.pos,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 560,
                child: CategoryIconPicker(value: 'food', onChanged: (_) {}),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final pickerRect = tester.getRect(find.byType(CategoryIconPicker));
      for (final label in [
        'All',
        'Meals',
        'Bakery & snacks',
        'Drinks',
        'Sweets',
        'Other',
      ]) {
        final chipRect = tester.getRect(find.widgetWithText(ChoiceChip, label));
        expect(chipRect.left, greaterThanOrEqualTo(pickerRect.left));
        expect(chipRect.right, lessThanOrEqualTo(pickerRect.right));
      }
      final grid = tester.getRect(find.byType(GridView));
      final tiles = find.descendant(
        of: find.byType(GridView),
        matching: find.byType(Material),
      );
      for (final element in tiles.evaluate()) {
        final rect = tester.getRect(find.byWidget(element.widget));
        expect(rect.top, greaterThanOrEqualTo(grid.top));
        expect(rect.bottom, lessThanOrEqualTo(grid.bottom));
      }
      final pages = (CategoryIcons.choices.length / 10).ceil();
      expect(find.text('1 / $pages'), findsOneWidget);
      await tester.tap(find.byTooltip('Next icons'));
      await tester.pumpAndSettle();
      expect(find.text('2 / $pages'), findsOneWidget);
      expect(find.text('Food'), findsNothing);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Drinks'));
      await tester.pumpAndSettle();
      expect(find.text('1 / 1'), findsOneWidget);
      expect(find.text('Coffee'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  test('persisted icon keys are unique and independent of category name', () {
    expect(
      CategoryIcons.choices.map((c) => c.key).toSet().length,
      CategoryIcons.choices.length,
    );
    final category = Category.fromJson({
      'id': 'custom',
      'name': 'අපේ අලුත් කෑම',
      'icon_key': 'coffee',
    });
    expect(CategoryIcons.resolve(category.iconKey).icon, Icons.coffee_rounded);
    expect(CategoryIcons.resolve('future_unknown_icon').key, 'food');
    expect(
      Category.fromJson({'id': 'old', 'name': 'Old category'}).iconKey,
      'food',
    );
    expect(CategoryIcons.resolve(null).key, 'food');
    expect(CategoryIcons.resolve('noodles').label, 'Noodles');
    expect(
      CategoryIcons.resolve('koththu').icon,
      isNot(CategoryIcons.resolve('noodles').icon),
    );
    expect(CategoryIcons.choices.length, greaterThan(40));
  });

  for (final width in [280.0, 460.0]) {
    testWidgets(
      'icon grid at $width selects and highlights icon without overflow',
      (tester) async {
        var value = 'food';
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.pos,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  child: SingleChildScrollView(
                    child: StatefulBuilder(
                      builder: (context, update) => CategoryIconPicker(
                        value: value,
                        onChanged: (key) => update(() => value = key),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'coffee');
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Coffee'));
        await tester.tap(find.text('Coffee'));
        await tester.pumpAndSettle();
        expect(value, 'coffee');
        final selectedIcon = find
            .ancestor(of: find.text('Coffee'), matching: find.byType(Material))
            .first;
        final material = tester.widget<Material>(selectedIcon);
        expect(material.clipBehavior, Clip.antiAlias);
        expect(material.color, AppTheme.posGreen.withValues(alpha: .12));
        expect(find.byIcon(Icons.check_circle), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'කොත්තු');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Koththu'));
        await tester.pumpAndSettle();
        expect(value, 'koththu');
        await tester.enterText(find.byType(TextField), 'no-such-icon');
        await tester.pumpAndSettle();
        expect(find.text('No icons match your search.'), findsOneWidget);
        expect(find.text('Selected: Koththu'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
