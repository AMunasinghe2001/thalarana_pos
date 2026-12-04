import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/core/widgets/pos_date_picker.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/accounts/presentation/accounts_page.dart';
import 'tablet_admin_layout_test.dart' show FakeAccounts;

void main() {
  testWidgets(
    'business overview blocks future calendar dates, ranges and next periods',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = (await tester.runAsync(
        () async => SupabaseClient('https://example.supabase.co', 'test-key'),
      ))!;
      await tester.pumpWidget(
        MaterialApp(home: AccountsPage(repository: FakeAccounts(client))),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (w) => w is IconButton && w.tooltip == 'Next period',
              ),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Choose date'));
      await tester.pumpAndSettle();
      final picker = tester.widget<PosDatePickerDialog>(
        find.byType(PosDatePickerDialog),
      );
      expect(picker.lastDate, DateUtils.dateOnly(BusinessDate.today()));
      Navigator.of(tester.element(find.byType(PosDatePickerDialog))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous period'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (w) => w is IconButton && w.tooltip == 'Next period',
              ),
            )
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.text('This year'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (w) => w is IconButton && w.tooltip == 'Next period',
              ),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Custom range'));
      await tester.pumpAndSettle();
      final range = tester.widget<DateRangePickerDialog>(
        find.byType(DateRangePickerDialog),
      );
      expect(range.lastDate, DateUtils.dateOnly(BusinessDate.calendarEnd));
      expect(
        range.selectableDayPredicate!(BusinessDate.today(), null, null),
        isTrue,
      );
      expect(
        range.selectableDayPredicate!(
          BusinessDate.today().add(const Duration(days: 1)),
          null,
          null,
        ),
        isFalse,
      );
      expect(
        range.selectableDayPredicate!(
          DateTime(BusinessDate.today().year + 1),
          null,
          null,
        ),
        isFalse,
      );
      expect(
        range.initialDateRange!.end,
        DateUtils.dateOnly(BusinessDate.today()),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => client.dispose());
    },
  );
}
