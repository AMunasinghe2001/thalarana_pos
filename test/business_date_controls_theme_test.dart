import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/accounts/presentation/business_date_controls.dart';

void main() {
  for (final theme in [AppTheme.light, AppTheme.pos]) {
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
        expect(find.text('Choose month'), findsOneWidget);
        await tester.tap(find.text('This week'));
        await tester.pumpAndSettle();
        expect(period, ReportPeriod.week);
        expect(find.text('Choose week'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
