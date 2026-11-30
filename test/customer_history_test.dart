import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/admin/data/admin_profile_model.dart';
import 'package:thalarana_pos/features/pos/presentation/widgets/customer_phone_dialog.dart';

void main() {
  group('Customer History Feature', () {
    test('AdminProfile model correctly holds and serializes customerHistoryEnabled', () {
      const defaultProfile = AdminProfile();
      expect(defaultProfile.customerHistoryEnabled, isFalse);

      final enabledProfile = defaultProfile.copyWith(customerHistoryEnabled: true);
      expect(enabledProfile.customerHistoryEnabled, isTrue);

      final json = enabledProfile.toJson();
      expect(json['customer_history_enabled'], isTrue);

      final deserialized = AdminProfile.fromJson(json);
      expect(deserialized.customerHistoryEnabled, isTrue);
    });

    testWidgets('CustomerPhoneDialog allows entering phone and saving', (tester) async {
      String? enteredPhone;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  enteredPhone = await showCustomerPhoneDialog(context);
                },
                child: const Text('Open Dialog'),
              ),
            ),
          ),
        ),
      );

      // Open dialog
      await tester.tap(find.text('Open Dialog'));
      await tester.pumpAndSettle();

      expect(find.text('Customer phone (optional)'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
      expect(find.text('Save customer'), findsOneWidget);

      // Enter phone
      await tester.enterText(find.byType(TextField), '0771234567');
      await tester.tap(find.text('Save customer'));
      await tester.pumpAndSettle();

      expect(enteredPhone, '0771234567');
    });

    testWidgets('CustomerPhoneDialog allows skipping without providing phone', (tester) async {
      String? enteredPhone = 'initial';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  enteredPhone = await showCustomerPhoneDialog(context);
                },
                child: const Text('Open Dialog'),
              ),
            ),
          ),
        ),
      );

      // Open dialog
      await tester.tap(find.text('Open Dialog'));
      await tester.pumpAndSettle();

      // Tap skip
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      expect(enteredPhone, isNull);
    });
  });
}
