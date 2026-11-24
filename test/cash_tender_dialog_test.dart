import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/pos/presentation/widgets/cash_tender_dialog.dart';

void main() {
  testWidgets('cash tender requires enough money and returns exact cents', (
    tester,
  ) async {
    int? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showCashTenderDialog(context, 165050);
              },
              child: const Text('Pay'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Pay'));
    await tester.pumpAndSettle();
    final continueButton = find.widgetWithText(FilledButton, 'Continue');
    expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);

    await tester.enterText(find.byType(TextFormField), '1600');
    await tester.pump();
    expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);
    expect(
      find.text('Cash received must cover the bill total.'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextFormField), '2000.50');
    await tester.pump();
    expect(find.text('Rs. 350.00'), findsOneWidget);
    expect(tester.widget<FilledButton>(continueButton).onPressed, isNotNull);
    await tester.tap(continueButton);
    await tester.pumpAndSettle();
    expect(result, 200050);
  });
}
