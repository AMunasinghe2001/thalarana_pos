import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/core/widgets/pos_dialog.dart';
import 'package:thalarana_pos/features/pos/presentation/widgets/cash_tender_dialog.dart';
import 'package:thalarana_pos/features/pos/presentation/widgets/split_payment_dialog.dart';
import 'package:thalarana_pos/features/pos/presentation/widgets/modifier_picker_dialog.dart';
import 'package:thalarana_pos/features/pos/data/models/menu_models.dart';

void main() {
  for (final theme in [AppTheme.light, AppTheme.pos]) {
    testWidgets('cash dialog has a closeable header on compact $theme', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showCashTenderDialog(context, 1000),
                child: const Text('Open cash'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open cash'));
      await tester.pumpAndSettle();
      expect(find.byType(PosDialogHeader), findsOneWidget);
      expect(find.byTooltip('Close'), findsOneWidget);
      expect(
        Theme.of(tester.element(find.byType(AlertDialog))).brightness,
        theme.brightness,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  }

  testWidgets('dialog entrance settles and respects reduced motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: Scaffold(
              body: Builder(
                builder: (inner) => TextButton(
                  onPressed: () => showPosDialog<void>(
                    context: inner,
                    builder: (dialogContext) => AlertDialog(
                      title: PosDialogHeader(
                        icon: Icons.warning_amber_rounded,
                        title: 'Alert',
                        subtitle: 'Needs attention',
                        onClose: () => Navigator.pop(dialogContext),
                      ),
                      content: const PosDialogTile(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('Stock is low'),
                        ),
                      ),
                    ),
                  ),
                  child: const Text('Open alert'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open alert'));
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.text('Stock is low'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
  });

  testWidgets('tapping outside a focused form dismisses it safely', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showCashTenderDialog(context, 1000),
              child: const Text('Open cash'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open cash'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isRegistered, isTrue);

    await tester.tapAt(const Offset(8, 8));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('split and customize forms fit compact tablet width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const item = MenuItem(
      id: 'rice',
      categoryId: 'food',
      name: 'Chicken rice',
      price: 850,
      modifiers: [
        ItemModifier(id: 'egg', itemId: 'rice', name: 'Extra egg', price: 80),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => showSplitPaymentDialog(context, 85000),
                  child: const Text('Split'),
                ),
                TextButton(
                  onPressed: () => showModifierPicker(context, item),
                  child: const Text('Customize'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    for (final label in ['Split', 'Customize']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.byType(PosDialogHeader), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
    }
  });
}
