import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/presentation/category_icons.dart';
import 'package:thalarana_pos/core/presentation/category_symbol.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';

void main() {
  testWidgets(
    'regional dishes use dedicated artwork and render at tablet sizes',
    (tester) async {
      final boundaryKey = GlobalKey();
      tester.view.physicalSize = const Size(900, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final choices = CategoryIcons.choices
          .where((c) => CategorySymbol.illustrated.contains(c.key))
          .toList();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.pos,
          home: Scaffold(
            body: RepaintBoundary(
              key: boundaryKey,
              child: ColoredBox(
                color: AppTheme.posPanel,
                child: GridView.count(
                  crossAxisCount: 5,
                  childAspectRatio: 1.15,
                  children: choices
                      .map(
                        (choice) => Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                CategorySymbol(
                                  iconKey: choice.key,
                                  size: 22,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 12),
                                CategorySymbol(
                                  iconKey: choice.key,
                                  size: 64,
                                  color: const Color(0xFFB8D7A7),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              choice.label,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(CategoryIcons.resolve('devilled').key, 'devilled');
      expect(CategoryIcons.resolve('soup').key, 'soup');
      expect(CategorySymbol.illustrated.contains('biryani'), isTrue);
      expect(find.byIcon(Icons.soup_kitchen_rounded), findsNothing);
      expect(find.byType(CustomPaint), findsWidgets);
      expect(tester.takeException(), isNull);
      if (const bool.fromEnvironment('WRITE_ICON_PREVIEW')) {
        await tester.runAsync(() async {
          final boundary =
              boundaryKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await boundary.toImage();
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('build').create(recursive: true);
          await File(
            'build/category-symbol-preview.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }
    },
  );
}
