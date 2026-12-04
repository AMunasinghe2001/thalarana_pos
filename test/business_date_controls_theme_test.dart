import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/accounts/presentation/business_date_controls.dart';

void main() {
  test('range label shows a single day once and a span for multiple days', () {
    final day = DateTime.utc(2026, 12, 4);
    expect(
      businessDateRangeLabel(DateTimeRange(start: day, end: day)),
      '2026-12-04',
    );
    expect(
      businessDateRangeLabel(
        DateTimeRange(start: DateTime.utc(2026, 12, 1), end: day),
      ),
      '2026-12-01 → 2026-12-04',
    );
    expect(businessDateRangeLabel(null), 'All dates');
  });

  for (final theme in [AppTheme.light, AppTheme.pos]) {
    testWidgets(
      'selected month and custom labels stay whole on tablet in ${theme.brightness}',
      (tester) async {
        tester.view.physicalSize = const Size(600, 960);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final range = DateTimeRange(
          start: DateTime.utc(2026, 12, 1),
          end: DateTime.utc(2026, 12, 4),
        );
        for (final selected in [
          AdminDatePreset.month,
          AdminDatePreset.custom,
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(16),
                  child: AdminDateFilterBar(
                    preset: selected,
                    range: range,
                    onChanged: (_, _) {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Choose date'), findsOneWidget);
          for (final label in ['This month', 'Custom range']) {
            final text = find.text(label);
            final chip = find.ancestor(
              of: text,
              matching: find.byType(ChoiceChip),
            );
            expect(
              tester.getRect(text).right,
              lessThan(tester.getRect(chip).right),
            );
            expect(tester.getRect(text).height, lessThan(27));
            expect(
              tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
              isFalse,
            );
          }
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets('date actions share one compact row in ${theme.brightness}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final today = BusinessDate.today();
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: AdminDateFilterBar(
                preset: AdminDatePreset.day,
                range: DateTimeRange(start: today, end: today),
                onChanged: (_, _) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final chip = find.byKey(const ValueKey('admin_date_preset_day'));
      final stepper = find.byKey(const ValueKey('admin_date_range_stepper'));
      final picker = find.byKey(const ValueKey('admin_date_picker'));
      expect(tester.getTopLeft(chip).dy, tester.getTopLeft(stepper).dy);
      expect(tester.getTopLeft(chip).dy, tester.getTopLeft(picker).dy);
      expect(
        tester.getTopLeft(stepper).dx,
        lessThan(tester.getTopLeft(chip).dx),
      );
      expect(tester.getSize(chip).height, 44);
      expect(tester.getSize(stepper).height, 44);
      expect(tester.getSize(picker).height, 44);
      for (final label in [
        'Today',
        'This week',
        'This month',
        'This year',
        'Custom range',
        'Choose date',
      ]) {
        final control = label == 'Choose date'
            ? find.byKey(const ValueKey('admin_date_picker'))
            : find.ancestor(
                of: find.text(label),
                matching: find.byType(ChoiceChip),
              );
        expect(tester.getSize(control).height, 44);
        final textRect = tester.getRect(find.text(label));
        final controlRect = tester.getRect(control);
        expect(textRect.left, greaterThan(controlRect.left));
        expect(textRect.right, lessThan(controlRect.right));
        expect(textRect.height, lessThan(24));
        expect(
          tester
              .renderObject<RenderParagraph>(find.text(label))
              .didExceedMaxLines,
          isFalse,
        );
      }
      final presetChip = find.ancestor(
        of: find.text('This week'),
        matching: find.byType(ChoiceChip),
      );
      final pickerChip = find.ancestor(
        of: find.text('Choose date'),
        matching: find.byType(ChoiceChip),
      );
      final customChip = find.ancestor(
        of: find.text('Custom range'),
        matching: find.byType(ChoiceChip),
      );
      expect(
        tester.getSize(pickerChip).height,
        tester.getSize(presetChip).height,
      );
      expect(
        tester.getSize(pickerChip).width,
        greaterThan(tester.getSize(presetChip).width),
      );
      expect(
        (tester.getSize(pickerChip).width - tester.getSize(customChip).width)
            .abs(),
        lessThan(28),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'date controls stay readable and selectable in ${theme.brightness}',
      (tester) async {
        tester.view.physicalSize = const Size(600, 960);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var period = ReportPeriod.month;
        var range = ReportRange.forPeriod(period, BusinessDate.today());
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: StatefulBuilder(
              builder: (context, update) => Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(16),
                  child: BusinessDateControls(
                    period: period,
                    range: range,
                    onChanged: (nextPeriod, nextRange) => update(() {
                      period = nextPeriod;
                      range = nextRange;
                    }),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Custom range'), findsOneWidget);
        expect(find.text('Choose date'), findsOneWidget);
        final todayChip = find.ancestor(
          of: find.text('Today'),
          matching: find.byType(ChoiceChip),
        );
        final customChip = find.ancestor(
          of: find.text('Custom range'),
          matching: find.byType(ChoiceChip),
        );
        expect(
          tester.getSize(todayChip).height,
          tester.getSize(customChip).height,
        );
        await tester.tap(find.text('This week'));
        await tester.pumpAndSettle();
        expect(period, ReportPeriod.week);
        expect(find.text('Choose date'), findsOneWidget);
        expect(
          find.text(
            businessDateRangeLabel(
              DateTimeRange(start: range.start, end: range.end),
            ),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('all dates, last seven days, and stepping use one callback', (
    tester,
  ) async {
    var preset = AdminDatePreset.all;
    DateTimeRange? range;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, update) => Scaffold(
            body: AdminDateFilterBar(
              preset: preset,
              range: range,
              showAllDates: true,
              showLastSeven: true,
              onChanged: (nextPreset, nextRange) => update(() {
                preset = nextPreset;
                range = nextRange;
              }),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('All dates'), findsWidgets);
    await tester.tap(find.text('Last 7 days'));
    await tester.pumpAndSettle();
    expect(preset, AdminDatePreset.lastSeven);
    expect(range!.end, BusinessDate.today());
    expect(range!.end.difference(range!.start).inDays, 6);
    await tester.tap(find.byTooltip('Previous period'));
    await tester.pumpAndSettle();
    expect(range!.end, BusinessDate.today().subtract(const Duration(days: 7)));
    await tester.tap(find.text('All dates').first);
    await tester.pumpAndSettle();
    expect(preset, AdminDatePreset.all);
    expect(range, isNull);
    expect(tester.takeException(), isNull);
  });
}
