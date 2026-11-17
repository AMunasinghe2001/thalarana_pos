import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/core/widgets/pos_select_field.dart';

void main() {
  testWidgets(
    'selector validates, selects, highlights and dismisses without changing value',
    (tester) async {
      String? value;
      final form = GlobalKey<FormState>();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.pos,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 160,
                child: StatefulBuilder(
                  builder: (context, update) => Form(
                    key: form,
                    child: PosSelectField<String>(
                      label: 'Payment',
                      value: value,
                      options: const [
                        PosSelectOption(
                          'cash',
                          'Cash',
                          Icons.payments_outlined,
                        ),
                        PosSelectOption('card', 'Card', Icons.credit_card),
                      ],
                      validator: (v) => v == null ? 'Choose a payment' : null,
                      onChanged: (v) => update(() => value = v),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final selector = find.byType(PopupMenuButton<String>);
      final popup = tester.widget<PopupMenuButton<String>>(selector);
      expect(popup.borderRadius, BorderRadius.circular(12));
      expect(popup.clipBehavior, Clip.antiAlias);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(selector));
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester.state<TooltipState>(find.byType(Tooltip)).ensureTooltipVisible(),
        isFalse,
      );
      await mouse.removePointer();
      expect(form.currentState!.validate(), isFalse);
      await tester.pumpAndSettle();
      expect(find.text('Choose a payment'), findsOneWidget);
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Card').last);
      await tester.pumpAndSettle();
      expect(value, 'card');
      expect(form.currentState!.validate(), isTrue);
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(value, 'card');
      expect(find.byType(PopupMenuItem<String>), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
