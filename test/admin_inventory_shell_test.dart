import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/features/admin/presentation/admin_home_page.dart';
import 'package:thalarana_pos/features/inventory/presentation/inventory_page.dart';
import 'package:thalarana_pos/features/pos/data/models/menu_models.dart';
import 'admin_home_test.dart' as dashboard;
import 'admin_history_shell_test.dart' show navigate;
import 'tablet_admin_layout_test.dart' as fixtures;

class CountingInventory extends fixtures.FakeInventory {
  CountingInventory(super.client);
  int loads = 0;
  @override
  Future<List<MenuItem>> fetchItems() {
    loads++;
    return super.fetchItems();
  }
}

void main() {
  for (final size in [
    const Size(1600, 900),
    const Size(960, 600),
    const Size(600, 960),
  ]) {
    testWidgets('inventory shares admin shell at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final client = (await tester.runAsync(
        () async => SupabaseClient('https://example.supabase.co', 'test-key'),
      ))!;
      final repository = CountingInventory(client);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(1.3)),
            child: child!,
          ),
          home: AdminHomePage(
            reportLoader: (_) async => dashboard.sample(),
            inventoryRepository: repository,
            menuRepository: fixtures.FakeMenu(client),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(repository.loads, 0);
      await navigate(tester, 'Inventory & Menu');
      expect(repository.loads, 1);
      expect(find.byType(Scaffold), findsOneWidget);
      expect(find.text('ADMIN · INVENTORY & MENU'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Dashboard'), findsOneWidget);
      if (size.width >= 950) {
        expect(
          tester.getTopLeft(find.text('CATEGORIES')).dx,
          greaterThan(tester.getTopLeft(find.text('Your inventory')).dx),
        );
      } else {
        expect(find.text('CATEGORIES'), findsNothing);
      }
      final search = find.descendant(
        of: find.byType(InventoryPage),
        matching: find.byType(TextFormField),
      );
      await tester.ensureVisible(search);
      await tester.enterText(search, 'no matching item');
      await tester.pumpAndSettle();
      await navigate(tester, 'Dashboard');
      await navigate(tester, 'Inventory & Menu');
      expect(repository.loads, 1);
      expect(find.text('no matching item'), findsOneWidget);
      if (size.width >= 1600) {
        tester.view.physicalSize = const Size(800, 1280);
        await tester.pumpAndSettle();
        expect(find.text('CATEGORIES'), findsNothing);
        expect(find.text('no matching item'), findsOneWidget);
        expect(find.widgetWithText(TextButton, 'Dashboard'), findsOneWidget);
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(find.text('CATEGORIES'), findsOneWidget);
        expect(repository.loads, 1);
      }
      await tester.tap(find.byTooltip('Refresh inventory'));
      await tester.pumpAndSettle();
      expect(repository.loads, 2);
      expect(find.text('no matching item'), findsOneWidget);
      await tester.enterText(search, '');
      await tester.pumpAndSettle();
      final newItem = find.widgetWithText(FilledButton, 'New item');
      await tester.ensureVisible(newItem);
      await tester.pumpAndSettle();
      await tester.tap(newItem);
      await tester.pumpAndSettle();
      expect(find.text('New menu item'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.pumpAndSettle();
      await navigate(tester, 'Dashboard');
      expect(find.text('ADMIN DASHBOARD'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => client.dispose());
    });
  }
}
