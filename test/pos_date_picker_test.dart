import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/core/widgets/pos_date_picker.dart';

void main() {
  testWidgets(
    'compact calendar respects leap-day bounds and supports date input',
    (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      DateTime? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  selected = await showPosDatePicker(
                    context: context,
                    initialDate: DateTime(2024, 2, 29),
                    firstDate: DateTime(2024, 2, 28),
                    lastDate: DateTime(2024, 2, 29),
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
      final disabledDay = tester.widget<TextButton>(
        find.ancestor(of: find.text('27'), matching: find.byType(TextButton)),
      );
      expect(disabledDay.onPressed, isNull);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.chevron_right),
            )
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.widgetWithIcon(IconButton, Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(find.text('March 2024'), findsOneWidget);
      final futureDay = find.ancestor(
        of: find.text('1'),
        matching: find.byType(TextButton),
      );
      expect(tester.widget<TextButton>(futureDay).onPressed, isNull);
      await tester.tap(find.text('1'), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '02/28/2024');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(selected, DateTime(2024, 2, 28));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(find.byType(PosDatePickerDialog), findsNothing);
      expect(selected, isNull);
    },
  );

  testWidgets(
    'calendar header has rounded animated hover and year/day selection works',
    (tester) async {
      DateTime? selected;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  selected = await showPosDatePicker(
                    context: context,
                    initialDate: DateTime(2026, 11, 18),
                    currentDate: DateTime(2026, 11, 18),
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2027, 12, 31),
                  );
                },
                child: const Text('Choose day'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Choose day'));
      await tester.pumpAndSettle();
      final header = find.text('November 2026');
      final button = tester.widget<TextButton>(
        find.byKey(const ValueKey('calendar-month-year')),
      );
      final shape = button.style!.shape!.resolve({})! as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(12));
      expect(
        button.style!.overlayColor!.resolve({WidgetState.hovered})!.a,
        greaterThan(0),
      );
      expect(
        button.style!.animationDuration,
        const Duration(milliseconds: 180),
      );
      final theme = Theme.of(tester.element(header));
      expect(theme.brightness, Brightness.light);
      expect(theme.hoverColor.a, greaterThan(0));
      // Keep keyboard feedback and shaped hover feedback on calendar cells.
      expect(theme.focusColor.a, greaterThan(0));
      expect(
        theme.datePickerTheme.dayOverlayColor!.resolve({
          WidgetState.hovered,
        })!.a,
        greaterThan(0),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(header));
      await tester.pumpAndSettle();
      await tester.tap(header);
      await tester.pumpAndSettle();
      expect(find.byType(YearPicker), findsOneWidget);
      await tester.tap(find.text('2025'));
      await tester.pumpAndSettle();
      expect(find.text('November 2025'), findsOneWidget);
      await tester.tap(find.text('19'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(selected, DateTime(2025, 11, 19));
      expect(tester.takeException(), isNull);
      await mouse.removePointer();
    },
  );
}
