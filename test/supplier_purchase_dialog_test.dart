import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/features/pos/data/models/menu_models.dart';
import 'package:thalarana_pos/features/suppliers/presentation/suppliers_page.dart';

void main() {
  testWidgets(
    'supplier purchase searches and selects tracked inventory items only',
    (tester) async {
      Object? saved;
      const items = [
        MenuItem(
          id: 'water',
          categoryId: 'drinks',
          name: 'Bottled Water 1L',
          price: 200,
          stockQuantity: 12,
        ),
        MenuItem(
          id: 'cola',
          categoryId: 'drinks',
          name: 'Cola 400ml',
          price: 200,
          stockQuantity: 8,
        ),
        MenuItem(
          id: 'rice',
          categoryId: 'food',
          name: 'Vegetable Fried Rice',
          price: 550,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.pos,
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () async {
                  saved = await showDialog<Object?>(
                    context: context,
                    builder: (_) => const SupplierPurchaseDialog(
                      trackedItems: items,
                      pendingReturnItems: [
                        {
                          'item_id': 'water',
                          'item_name': 'Bottled Water 1L',
                          'pending_stock_units': 24,
                        },
                      ],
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
      final itemField = find.widgetWithText(
        TextField,
        'Tracked inventory item',
      );
      await tester.tap(itemField);
      await tester.pumpAndSettle();
      expect(find.text('Bottled Water 1L'), findsOneWidget);
      expect(find.text('Cola 400ml'), findsOneWidget);
      expect(find.text('Vegetable Fried Rice'), findsNothing);

      await tester.enterText(itemField, 'water');
      await tester.pumpAndSettle();

      expect(find.text('Bottled Water 1L'), findsOneWidget);
      expect(find.text('Cola 400ml'), findsNothing);
      expect(find.text('Vegetable Fried Rice'), findsNothing);

      await tester.tap(find.text('Bottled Water 1L'));
      await tester.pumpAndSettle();
      expect(find.text('Rs. 200.00'), findsOneWidget);
      expect(
        find.widgetWithText(TextField, 'New selling price Rs. (optional)'),
        findsOneWidget,
      );
      await tester.tap(find.text('Single units'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Case').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Contains inner packs / boxes'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Qty bought'), '3');
      await tester.enterText(
        find.widgetWithText(TextField, 'Packs inside'),
        '10',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Single items inside each pack / box'),
        '20',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Cost per purchase unit Rs.'),
        '4200',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'New selling price Rs. (optional)'),
        '220',
      );
      await tester.pump();
      expect(find.text('Stock to add · 600 individual items'), findsOneWidget);
      expect(
        find.textContaining(
          'Previous return awaiting this purchase · 24 individual items',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Available return credit'), findsNothing);
      expect(find.textContaining('Credit applied'), findsNothing);
      await tester.tap(find.text('Save purchase'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      final draft = saved as dynamic;
      expect(draft.lines.single['selling_price_cents'], 22000);
      expect(find.text('Record supplier purchase'), findsNothing);
    },
  );

  testWidgets('supplier return converts cases to stock and supplier credit', (
    tester,
  ) async {
    Object? saved;
    final lines = <Map<String, dynamic>>[
      {
        'purchase_item_id': 'purchase-line-1',
        'item_id': 'cola',
        'description': 'Cola 400ml',
        'quantity': 10,
        'purchase_unit': 'case',
        'units_per_purchase_unit': 24,
        'stock_units': 240,
        'returned_quantity': 1,
        'returnable_quantity': 9,
        'unit_cost_cents': 380000,
      },
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.pos,
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () async {
                saved = await showDialog<Object?>(
                  context: context,
                  builder: (_) =>
                      SupplierReturnDialog(purchaseNumber: 2084, lines: lines),
                );
              },
              child: const Text('Return'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Return'));
    await tester.pumpAndSettle();
    expect(find.text('Available 9 cases · 24 items each'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Return qty'), '2');
    await tester.pump();
    expect(find.text('Stock decrease · 48 items'), findsOneWidget);
    expect(find.text('Supplier credit · Rs. 7600.00'), findsOneWidget);

    await tester.tap(find.text('Save return'));
    await tester.pumpAndSettle();
    expect(saved, isNotNull);
    expect(find.textContaining('Return goods · Purchase'), findsNothing);
  });

  testWidgets('supplier stock return deducts from current pooled stock', (
    tester,
  ) async {
    Object? saved;
    final items = <Map<String, dynamic>>[
      {
        'item_id': 'cola',
        'item_name': 'Cola 400ml',
        'stock_quantity': 48,
        'purchase_unit': 'case',
        'units_per_purchase_unit': 24,
        'unit_credit_cents': 380000,
      },
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.pos,
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () async {
                saved = await showDialog<Object?>(
                  context: context,
                  builder: (_) => SupplierStockReturnDialog(items: items),
                );
              },
              child: const Text('Return goods'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Return goods'));
    await tester.pumpAndSettle();
    expect(find.text('Return goods from current stock'), findsOneWidget);
    expect(find.textContaining('This uses pooled stock'), findsOneWidget);
    expect(find.textContaining('Purchase #'), findsNothing);

    final returnItemField = find.widgetWithText(
      TextField,
      'Item supplied by this supplier',
    );
    await tester.tap(returnItemField);
    await tester.pumpAndSettle();
    expect(find.text('Cola 400ml'), findsOneWidget);
    await tester.tap(find.text('Cola 400ml'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Current stock · 48'), findsOneWidget);
    expect(find.text('Case'), findsOneWidget);
    expect(
      (tester
          .widget<TextField>(
            find.widgetWithText(TextField, 'Credit per Case Rs.'),
          )
          .controller
          ?.text),
      '3800.00',
    );

    await tester.enterText(find.widgetWithText(TextField, 'Return qty'), '1');
    await tester.pump();
    expect(find.text('Stock to remove · 24 individual items'), findsOneWidget);
    expect(find.text('After return · 24 in pooled stock'), findsOneWidget);
    expect(find.text('Stock decrease · 24 items'), findsOneWidget);
    expect(find.text('Supplier credit · Rs. 3800.00'), findsOneWidget);

    await tester.tap(find.text('Save return'));
    await tester.pumpAndSettle();
    expect(saved, isNotNull);
  });
}
