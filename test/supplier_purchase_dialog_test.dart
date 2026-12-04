import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/features/pos/data/models/menu_models.dart';
import 'package:thalarana_pos/features/suppliers/presentation/suppliers_page.dart';

void main() {
  testWidgets(
    'supplier purchase selects and changes tracked inventory items only',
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
                          'pending_credit_cents': 380000,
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
      await tester.tap(find.text('Select an item'));
      await tester.pumpAndSettle();
      expect(find.text('Bottled Water 1L'), findsOneWidget);
      expect(find.text('Cola 400ml'), findsOneWidget);
      expect(find.text('Vegetable Fried Rice'), findsNothing);

      await tester.tap(find.text('Bottled Water 1L'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bottled Water 1L'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cola 400ml').last);
      await tester.pumpAndSettle();
      expect(find.text('Rs. 200.00'), findsOneWidget);
      await tester.tap(find.text('Cola 400ml'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bottled Water 1L').last);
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
      final innerPacks = find.text('Contains inner packs / boxes');
      await tester.ensureVisible(innerPacks);
      await tester.tap(innerPacks);
      await tester.pumpAndSettle();
      final quantity = find.widgetWithText(TextField, 'Qty bought');
      await tester.ensureVisible(quantity);
      await tester.enterText(quantity, '3');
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
      await tester.enterText(
        find.widgetWithText(TextField, 'Free individual items'),
        '5',
      );
      await tester.pump();
      expect(
        find.text('Stock to add · 600 paid + 5 free = 605 individual items'),
        findsOneWidget,
      );
      expect(find.text('Purchase total · Rs. 12600.00'), findsOneWidget);
      expect(
        find.textContaining(
          'Previous return awaiting this item · 24 individual items · Credit Rs. 3800.00',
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
      expect(draft.lines.single['free_stock_units'], 5);
      expect(draft.lines.single['stock_units'], 605);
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

  testWidgets('supplier stock return uses the selected purchase price batch', (
    tester,
  ) async {
    Object? saved;
    final items = <Map<String, dynamic>>[
      {
        'purchase_item_id': 'purchase-line-cola-old',
        'stock_price_batch_id': 'price-batch-cola-old',
        'item_id': 'cola',
        'item_name': 'Cola 400ml',
        'stock_quantity': 48,
        'batch_stock_quantity': 24,
        'purchase_number': 7,
        'purchase_date': '2026-11-20',
        'supplier_invoice': 'COLA-OLD-7',
        'purchase_unit': 'case',
        'units_per_purchase_unit': 24,
        'unit_credit_cents': 380000,
        'selling_price_cents': 20000,
      },
      {
        'purchase_item_id': 'purchase-line-cola-new',
        'stock_price_batch_id': 'price-batch-cola-new',
        'item_id': 'cola',
        'item_name': 'Cola 400ml',
        'stock_quantity': 48,
        'batch_stock_quantity': 24,
        'purchase_number': 9,
        'purchase_date': '2026-11-27',
        'supplier_invoice': 'COLA-NEW-9',
        'purchase_unit': 'case',
        'units_per_purchase_unit': 24,
        'unit_credit_cents': 420000,
        'selling_price_cents': 22000,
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
    expect(find.textContaining('exact purchase batch'), findsOneWidget);

    final returnItemField = find.widgetWithText(
      TextField,
      'Item supplied by this supplier',
    );
    await tester.tap(returnItemField);
    await tester.pumpAndSettle();
    expect(find.text('Cola 400ml'), findsOneWidget);
    await tester.tap(find.text('Cola 400ml'));
    await tester.pumpAndSettle();

    expect(find.text('Purchase batch (old / new stock)'), findsOneWidget);
    final batchField = find.text('Purchase batch (old / new stock)');
    await tester.ensureVisible(batchField);
    await tester.tap(batchField);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Purchase #7').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('Purchase #7'), findsOneWidget);
    expect(find.textContaining('Current total stock · 48'), findsOneWidget);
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
    expect(find.text('Selected batch after return · 0 items'), findsOneWidget);
    expect(find.text('Stock decrease · 24 items'), findsOneWidget);
    expect(find.text('Supplier credit · Rs. 3800.00'), findsOneWidget);

    await tester.tap(find.text('Save return'));
    await tester.pumpAndSettle();
    expect(saved, isNotNull);
    final draft = saved as dynamic;
    expect(draft.lines.single['purchase_item_id'], 'purchase-line-cola-old');
    expect(draft.lines.single['stock_price_batch_id'], 'price-batch-cola-old');
  });
}
