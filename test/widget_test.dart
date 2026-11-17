import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/main.dart';

void main() {
  testWidgets('POS landing screen renders', (tester) async {
    await tester.pumpWidget(const ThalaranaPosApp());

    expect(find.text('Thalarana POS'), findsOneWidget);
    expect(find.text('Rice & Koththu POS'), findsOneWidget);
  });
}
