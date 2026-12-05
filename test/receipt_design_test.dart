import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/features/orders/data/order_history_repository.dart';
import 'package:thalarana_pos/features/printer/data/printer_service.dart';
import 'package:thalarana_pos/features/printer/data/receipt_settings.dart';
import 'package:thalarana_pos/features/printer/presentation/receipt_design_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('receipt design is saved and loaded on the device', () async {
    SharedPreferences.setMockInitialValues({});
    const repository = ReceiptSettingsRepository();
    expect((await repository.load()).storeName, 'Thal Arana Restaurant');

    await repository.save(
      const ReceiptSettings(
        storeName: 'Thalarana Test Branch',
        address: 'Main Street',
        phone: '011 234 5678',
        footer: 'Visit again',
        showLogo: true,
        layout: ReceiptLayout.itemized,
      ),
    );
    final saved = await repository.load();
    expect(saved.storeName, 'Thalarana Test Branch');
    expect(saved.address, 'Main Street');
    expect(saved.showLogo, isTrue);
    expect(saved.layout, ReceiptLayout.itemized);
  });

  test('itemized receipt uses saved design and keeps correct totals', () async {
    SharedPreferences.setMockInitialValues({});
    const repository = ReceiptSettingsRepository();
    await repository.save(
      const ReceiptSettings(
        storeName: 'Thalarana Test Branch',
        address: 'Main Street',
        footer: 'Visit again',
        layout: ReceiptLayout.itemized,
      ),
    );
    final bytes = await PrinterService(settingsRepository: repository)
        .buildReceiptBytes(
          orderNumber: 25,
          dateTime: DateTime.utc(2026, 11, 24),
          lines: const [ReceiptLine('Chicken Koththu', 2, 850)],
          total: 1600,
          subtotal: 1700,
          discount: 100,
          cashReceived: 2000,
        );
    final output = latin1.decode(bytes);
    expect(output, contains('Thalarana Test Branch'));
    expect(output, contains('Main Street'));
    expect(output, contains('NO ITEM'));
    expect(
      output,
      contains('------------------------------------------------'),
    );
    expect(output, contains('Chicken Koththu'));
    expect(output, contains('1700.00'));
    expect(output, contains('1600.00'));
    expect(output, contains('Change'));
    expect(output, contains('400.00'));
    expect(output, contains('Visit again'));
  });

  test('enabled logo adds raster image command to receipt', () async {
    final bytes = await PrinterService().buildReceiptBytes(
      orderNumber: 26,
      dateTime: DateTime.utc(2026, 11, 24),
      lines: const [ReceiptLine('Chicken Koththu', 1, 850)],
      total: 850,
      receiptSettings: const ReceiptSettings(showLogo: true),
    );
    expect(bytes.length, greaterThan(500));
    expect(latin1.decode(bytes), contains('Thal Arana Restaurant'));
  });

  test('XP-80T paper-out re-sends the same rendered receipt once', () async {
    final statuses = <bool>[false, true, true, false];
    final writes = <List<int>>[];
    final printer = PrinterService(
      connectedOverride: () async => true,
      paperOutOverride: () async => statuses.removeAt(0),
      writeOverride: (bytes) async => writes.add(List<int>.from(bytes)),
      delayOverride: (_) async {},
    );

    await printer.printReceipt(
      orderNumber: 42,
      dateTime: DateTime.utc(2026, 11, 27),
      lines: const [ReceiptLine('Cola 400ml', 1, 200)],
      total: 200,
      receiptSettings: const ReceiptSettings(),
    );

    expect(writes, hasLength(2));
    expect(writes[1], writes[0]);
    expect(statuses, isEmpty);
  });

  test('XP-80T paper status ignores near-end and detects paper end', () {
    expect(PrinterService.xp80PaperIsOut(0x0c), isFalse);
    expect(PrinterService.xp80PaperIsOut(0x20), isTrue);
    expect(PrinterService.xp80PaperIsOut(0x60), isTrue);
  });

  testWidgets('receipt editor fits tablet portrait and landscape widths', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    for (final width in [800.0, 1280.0]) {
      await tester.binding.setSurfaceSize(Size(width, 900));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.pos,
          home: const Scaffold(body: ReceiptDesignPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Receipt design'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('receipt editor panels follow light and dark themes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    for (final theme in [AppTheme.light, AppTheme.pos]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(body: ReceiptDesignPage()),
        ),
      );
      await tester.pumpAndSettle();
      final panels = tester
          .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
          .where(
            (panel) =>
                panel.decoration is BoxDecoration &&
                (panel.decoration! as BoxDecoration).borderRadius ==
                    BorderRadius.circular(20),
          )
          .toList();
      expect(panels, hasLength(2));
      for (final panel in panels) {
        expect(
          (panel.decoration! as BoxDecoration).color,
          theme.brightness == Brightness.dark
              ? const Color(0xFF202623)
              : Colors.white,
        );
      }
      expect(find.text('Printed details'), findsOneWidget);
      expect(find.text('Live preview'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('sample print sends the edited design without saving a sale', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final printer = _SamplePrinter();
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.pos,
        home: Scaffold(body: ReceiptDesignPage(printer: printer)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Business name'),
      'Test counter',
    );
    await tester.ensureVisible(find.text('Print sample'));
    await tester.tap(find.text('Print sample'));
    await tester.pumpAndSettle();
    expect(printer.writes, 1);
    expect(printer.settings?.storeName, 'Test counter');
    expect(printer.label, contains('NOT A SALE'));
    expect(printer.total, 2400);
    expect(find.textContaining('No sale was created'), findsOneWidget);
    await tester.binding.setSurfaceSize(null);
  });
  test(
    'KOT bytes contains item sequence and preparation information',
    () async {
      final bytes = await PrinterService().buildKotBytes(
        orderNumber: 5225,
        dateTime: DateTime.utc(2026, 11, 24, 12, 32),
        lines: const [
          ReceiptLine(
            'Mixed Fried Rice',
            2,
            1150,
            modifiers: [
              ReceiptModifier(
                id: null,
                name: 'Extra chicken',
                quantity: 1,
                unitCents: 20000,
              ),
            ],
          ),
          ReceiptLine('Chicken Koththu', 1, 850),
        ],
        orderType: 'takeaway',
      );
      final text = latin1.decode(bytes);
      expect(text, contains('KITCHEN ORDER (KOT)'));
      expect(text, contains('Order #5225'));
      expect(text, contains('TAKEAWAY'));
      expect(text, contains('QTY'));
      expect(text, contains('2x'));
      expect(text, contains('1. Mixed Fried Rice'));
      expect(text, contains('>> Extra chicken x1'));
      expect(text, contains('1x'));
      expect(text, contains('2. Chicken Koththu'));
      expect(text, contains('Total items: 3'));
    },
  );

  testWidgets('live preview switches between customer bill and cook KOT', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.pos,
        home: const Scaffold(body: ReceiptDesignPage()),
      ),
    );
    await tester.pumpAndSettle();

    // Initially shows customer bill
    expect(find.text('Live preview'), findsOneWidget);
    expect(find.text('Customer bill'), findsOneWidget);
    expect(find.text("Cook's KOT"), findsOneWidget);
    expect(find.text('TOTAL'), findsOneWidget);

    // Switch to Cook's KOT preview
    await tester.tap(find.text("Cook's KOT"));
    await tester.pumpAndSettle();

    expect(find.text('ITEM / PREPARATION'), findsOneWidget);
    expect(find.text('Total items: 2'), findsOneWidget);
    expect(find.text('--- KITCHEN COPY ---'), findsOneWidget);

    await tester.binding.setSurfaceSize(null);
  });
}

class _SamplePrinter extends PrinterService {
  int writes = 0;
  ReceiptSettings? settings;
  String? label;
  double? total;
  bool? printKotAlso;

  @override
  Future<void> printReceipt({
    required int orderNumber,
    String? orderLabel,
    required DateTime dateTime,
    required List<ReceiptLine> lines,
    required double total,
    String orderType = 'takeaway',
    double discount = 0,
    String paymentMethod = 'cash',
    double? subtotal,
    double? cashReceived,
    ReceiptSettings? receiptSettings,
    bool printKotAlso = false,
  }) async {
    writes++;
    settings = receiptSettings;
    label = orderLabel;
    this.total = total;
    this.printKotAlso = printKotAlso;
  }
}
