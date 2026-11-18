import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/main.dart';

void main() {
  testWidgets(
    'root protects tablet routes from system navigation in both orientations',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(
        left: 20,
        right: 20,
        bottom: 24,
      );
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      for (final size in [const Size(1280, 800), const Size(800, 1280)]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          const ThalaranaPosApp(
            home: Scaffold(body: SizedBox.expand(key: ValueKey('content'))),
          ),
        );
        await tester.pumpAndSettle();
        final rect = tester.getRect(find.byKey(const ValueKey('content')));
        expect(rect.left, 20);
        expect(rect.right, size.width - 20);
        expect(rect.bottom, size.height - 24);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
