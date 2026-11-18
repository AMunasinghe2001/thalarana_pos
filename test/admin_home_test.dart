import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/security/admin_pin_verifier.dart';
import 'package:thalarana_pos/core/widgets/admin_passcode_dialog.dart';
import 'package:thalarana_pos/features/admin/presentation/admin_home_page.dart';
import 'package:thalarana_pos/main.dart';

Widget section(String name) => Scaffold(
  appBar: AppBar(title: Text('$name page')),
  body: const Text('Section content'),
);

AdminHomePage home() => AdminHomePage(
  accountsBuilder: (_) => section('Accounts'),
  historyBuilder: (_) => section('History'),
  inventoryBuilder: (_) => section('Inventory'),
);

void main() {
  for (final size in [
    const Size(1280, 800),
    const Size(800, 1280),
    const Size(960, 600),
    const Size(600, 480),
  ]) {
    testWidgets(
      'admin home fits $size and each section returns directly home',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(1.3)),
              child: child!,
            ),
            home: home(),
          ),
        );
        await tester.pumpAndSettle();
        for (final entry in {
          'Sales & Accounts': 'Accounts',
          'Order History': 'History',
          'Inventory & Menu': 'Inventory',
        }.entries) {
          await tester.ensureVisible(find.text(entry.key));
          await tester.pumpAndSettle();
          await tester.tap(find.text(entry.key));
          await tester.pumpAndSettle();
          expect(find.text('${entry.value} page'), findsOneWidget);
          await tester.pageBack();
          await tester.pumpAndSettle();
          expect(find.text('ADMIN HOME'), findsOneWidget);
          expect(find.byType(AdminPasscodeDialog), findsNothing);
          expect(tester.takeException(), isNull);
        }
      },
    );
  }

  testWidgets(
    'PIN entry gates home, leaving returns to POS and re-entry asks again',
    (tester) async {
      final verifier = AdminPinVerifier(pinProvider: () => '0421');
      await tester.pumpWidget(
        ThalaranaPosApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () => openAdminProtectedPage(
                  context,
                  verifier: verifier,
                  builder: (_) => home(),
                ),
                child: const Text('Admin'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Admin'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminHomePage), findsNothing);
      await tester.enterText(find.byType(TextField), '0421');
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();
      expect(find.text('ADMIN HOME'), findsOneWidget);
      await tester.tap(find.byTooltip('Back to POS'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminHomePage), findsNothing);
      await tester.tap(find.text('Admin'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminPasscodeDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(AdminHomePage), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
