import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/security/admin_pin_verifier.dart';
import 'package:thalarana_pos/core/widgets/admin_passcode_dialog.dart';

void main() {
  test(
    'PIN preserves leading zeros and malformed configuration fails closed',
    () {
      final verifier = AdminPinVerifier(pinProvider: () => '0421');
      expect(verifier.verify('421'), AdminPinResult.incorrect);
      expect(verifier.verify('0421'), AdminPinResult.accepted);
      expect(
        AdminPinVerifier(pinProvider: () => 'invalid').verify('1234'),
        AdminPinResult.invalidConfiguration,
      );
    },
  );
  test(
    'five failures lock the shared verifier and correct PIN works after cooldown',
    () {
      var now = DateTime.utc(2026, 11, 18);
      final verifier = AdminPinVerifier(
        pinProvider: () => '0421',
        clock: () => now,
      );
      for (var i = 0; i < 4; i++) {
        expect(verifier.verify('0000'), AdminPinResult.incorrect);
      }
      expect(verifier.verify('0000'), AdminPinResult.locked);
      expect(verifier.verify('0421'), AdminPinResult.locked);
      expect(verifier.remainingSeconds, 30);
      now = now.add(const Duration(seconds: 31));
      expect(verifier.verify('0421'), AdminPinResult.accepted);
      expect(verifier.remainingSeconds, 0);
    },
  );

  for (final page in ['Inventory', 'Admin']) {
    testWidgets(
      '$page route opens only after a valid PIN; returning prompts again',
      (tester) async {
        final verifier = AdminPinVerifier(pinProvider: () => '0421');
        var bills = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, update) => Scaffold(
                body: Column(
                  children: [
                    TextButton(
                      onPressed: () => update(() => bills++),
                      child: Text('Bill items: $bills'),
                    ),
                    TextButton(
                      onPressed: () => openAdminProtectedPage(
                        context,
                        verifier: verifier,
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: Text('$page protected')),
                          body: const Text('Admin content'),
                        ),
                      ),
                      child: Text('Open $page'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Bill items: 0'));
        await tester.pump();
        expect(find.text('Bill items: 1'), findsOneWidget);
        await tester.tap(find.text('Open $page'));
        await tester.pumpAndSettle();
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.obscureText, isTrue);
        expect(field.enableInteractiveSelection, isFalse);
        await tester.enterText(find.byType(TextField), '042');
        final controller = field.controller!;
        final selection = controller.selection;
        final peek = find.byKey(const Key('admin-pin-peek'));
        final press = await tester.startGesture(tester.getCenter(peek));
        await tester.pump();
        expect(
          tester.widget<TextField>(find.byType(TextField)).obscureText,
          isFalse,
        );
        expect(controller.text, '042');
        expect(controller.selection, selection);
        expect(field.focusNode!.hasFocus, isTrue);
        await press.up();
        await tester.pump();
        expect(
          tester.widget<TextField>(find.byType(TextField)).obscureText,
          isTrue,
        );
        expect(controller.text, '042');
        final cancelledPress = await tester.startGesture(tester.getCenter(peek));
        await tester.pump();
        expect(tester.widget<TextField>(find.byType(TextField)).obscureText, isFalse);
        await cancelledPress.cancel();
        await tester.pump();
        expect(tester.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
        await tester.enterText(find.byType(TextField), '9999');
        await tester.tap(peek);
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(find.byType(TextField)).obscureText,
          isTrue,
        );
        expect(find.text('Hide PIN'), findsNothing);
        await tester.tap(find.text('Unlock'));
        await tester.pumpAndSettle();
        expect(find.text('Incorrect Passcode'), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).obscureText,
          isTrue,
        );
        expect(controller.text, isEmpty);
        expect(find.text('Admin content'), findsNothing);
        await tester.enterText(find.byType(TextField), '0421');
        await tester.tap(find.text('Unlock'));
        await tester.pumpAndSettle();
        expect(find.text('$page protected'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open $page'));
        await tester.pumpAndSettle();
        expect(find.byType(AdminPasscodeDialog), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).obscureText,
          isTrue,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Admin content'), findsNothing);
        expect(find.text('Bill items: 1'), findsOneWidget);
      },
    );
  }
  testWidgets(
    'outside dismissal returns false and numeric input is limited to four digits',
    (tester) async {
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showAdminPasscodeDialog(
                    context,
                    verifier: AdminPinVerifier(pinProvider: () => '0421'),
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
      await tester.enterText(find.byType(TextField), 'ab123456');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '1234',
      );
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(result, isFalse);
      expect(find.byType(AdminPasscodeDialog), findsNothing);
    },
  );
  testWidgets('lockout continues after dialog is closed and reopened', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 11, 18);
    final verifier = AdminPinVerifier(
      pinProvider: () => '0421',
      clock: () => now,
    );
    for (var i = 0; i < 5; i++) {
      verifier.verify('0000');
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  showAdminPasscodeDialog(context, verifier: verifier),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('admin-pin-peek')))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    now = now.add(const Duration(seconds: 31));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });
}
