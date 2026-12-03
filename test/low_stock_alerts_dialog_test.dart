import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/core/widgets/pos_dialog.dart';
import 'package:thalarana_pos/features/pos/data/models/menu_models.dart';
import 'package:thalarana_pos/features/pos/presentation/widgets/low_stock_alerts_dialog.dart';

void main() {
  const alerts = [
    MenuItem(
      id: 'coffee',
      categoryId: 'drinks',
      name: 'Iced Coffee 250ml',
      price: 250,
      stockQuantity: 0,
    ),
    MenuItem(
      id: 'pudding',
      categoryId: 'dessert',
      name: 'Caramel Pudding Cup',
      price: 200,
      stockQuantity: 3,
    ),
  ];
  for (final theme in [AppTheme.light, AppTheme.pos]) {
    for (final size in [const Size(320, 568), const Size(900, 600)]) {
      testWidgets(
        'low stock cards have spacing without dividers on $size ${theme.brightness}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => showPosDialog<void>(
                      context: context,
                      builder: (_) => const LowStockAlertsDialog(items: alerts),
                    ),
                    child: const Text('Open alerts'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Open alerts'));
          await tester.pumpAndSettle();
          expect(find.byType(PosDialogTile), findsNWidgets(2));
          expect(find.byType(Divider), findsNothing);
          expect(find.text('Iced Coffee 250ml'), findsOneWidget);
          expect(find.text('Caramel Pudding Cup'), findsOneWidget);
          expect(
            tester.getSize(find.byKey(const Key('low-stock-list'))).height,
            lessThan(260),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
