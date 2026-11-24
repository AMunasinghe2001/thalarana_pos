import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thalarana_pos/core/theme/app_theme.dart';
import 'package:thalarana_pos/features/printer/data/printer_service.dart';
import 'package:thalarana_pos/features/printer/data/receipt_settings.dart';
import 'package:thalarana_pos/features/printer/presentation/receipt_design_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('receipt design is saved and loaded on the device', () async {
    SharedPreferences.setMockInitialValues({});
    const repository = ReceiptSettingsRepository();
    expect((await repository.load()).storeName, 'Thalarana Restaurant');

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
    expect(latin1.decode(bytes), contains('Thalarana Restaurant'));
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
}

class _SamplePrinter extends PrinterService {
  int writes = 0;
  ReceiptSettings? settings;
  String? label;
  double? total;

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
  }) async {
    writes++;
    settings = receiptSettings;
    label = orderLabel;
    this.total = total;
  }
}
