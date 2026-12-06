import 'dart:io';
import 'package:flutter/services.dart';
import 'package:blue_thermal_printer/blue_thermal_printer.dart';
import 'package:esc_pos_utils/esc_pos_utils.dart';
import 'package:image/image.dart' as img;
import 'package:serial_port_win32/serial_port_win32.dart' as windows_serial;
import '../../../core/presentation/business_time.dart';
import '../../../core/widgets/software_attribution.dart';
import '../../orders/data/order_history_repository.dart';
import 'receipt_settings.dart';

class ReceiptLine {
  const ReceiptLine(
    this.name,
    this.quantity,
    this.unitPrice, {
    this.storedSubtotal,
    this.modifiers = const [],
    this.modifiersPerItem = false,
  });
  final String name;
  final int quantity;
  final double unitPrice;
  final double? storedSubtotal;
  final List<ReceiptModifier> modifiers;
  final bool modifiersPerItem;
  double get subtotal => storedSubtotal ?? quantity * unitPrice;
}

class PrinterService {
  PrinterService({
    ReceiptSettingsRepository? settingsRepository,
    Future<void> Function(Uint8List bytes)? writeOverride,
    Future<bool> Function()? connectedOverride,
    Future<bool?> Function()? paperOutOverride,
    Future<void> Function(Duration duration)? delayOverride,
  }) : _settingsRepository =
           settingsRepository ?? const ReceiptSettingsRepository(),
       _writeOverride = writeOverride,
       _connectedOverride = connectedOverride,
       _paperOutOverride = paperOutOverride,
       _delay = delayOverride ?? Future<void>.delayed;

  final ReceiptSettingsRepository _settingsRepository;
  final Future<void> Function(Uint8List bytes)? _writeOverride;
  final Future<bool> Function()? _connectedOverride;
  final Future<bool?> Function()? _paperOutOverride;
  final Future<void> Function(Duration duration) _delay;
  static bool _writing = false;
  static windows_serial.SerialPort? _windowsPort;
  String? get connectedWindowsPortName =>
      Platform.isWindows && (_windowsPort?.isOpened ?? false)
      ? _windowsPort!.portName
      : null;
  final BlueThermalPrinter _printer = BlueThermalPrinter.instance;
  Future<List<BluetoothDevice>> pairedDevices() => _printer.getBondedDevices();
  Future<void> connect(BluetoothDevice device) async =>
      _printer.connect(device);

  /// Windows Bluetooth Classic printers expose an outgoing SPP COM port.
  /// Only those ports are shown; incoming ports and unrelated serial hardware
  /// cannot be mistaken for a receipt printer.
  List<windows_serial.PortInfo> windowsBluetoothPorts() {
    if (!Platform.isWindows) return const [];
    return windows_serial.SerialPort.getPortsWithFullMessages()
        .where(
          (port) =>
              port.hardwareID.toUpperCase().contains('BTHENUM') &&
              port.deviceInstanceId.toUpperCase().contains('_LOCALMFG') &&
              !port.deviceInstanceId.toUpperCase().contains('000000000000'),
        )
        .toList();
  }

  Future<void> connectWindowsPort(String portName) async {
    if (!Platform.isWindows) throw UnsupportedError('Windows only');
    if (!windowsBluetoothPorts().any((p) => p.portName == portName)) {
      throw StateError(
        'The selected outgoing Bluetooth printer port is unavailable.',
      );
    }
    if (_windowsPort?.portName == portName && _windowsPort!.isOpened) return;
    final previousPort = _windowsPort;
    _windowsPort = null;
    previousPort?.close();
    final port = windows_serial.SerialPort(
      portName,
      openNow: false,
      BaudRate: 9600,
      ByteSize: 8,
    );
    try {
      await port.open();
      _windowsPort = port;
    } catch (_) {
      // Do not retain a half-open handle after Windows rejects the port.
      port.close();
      rethrow;
    }
  }

  Future<void> disconnect() async {
    if (Platform.isWindows) {
      _windowsPort?.close();
      _windowsPort = null;
    } else {
      await _printer.disconnect();
    }
  }

  Future<bool> get isConnected async {
    final check = _connectedOverride;
    if (check != null) return check();
    return Platform.isWindows
        ? (_windowsPort?.isOpened ?? false)
        : (await _printer.isConnected ?? false);
  }

  Future<void> _write(Uint8List bytes) async {
    final write = _writeOverride;
    if (write != null) {
      await write(bytes);
      return;
    }
    if (Platform.isWindows) {
      final port = _windowsPort;
      if (port == null || !port.isOpened) {
        throw StateError('Connect the Bluetooth printer first.');
      }
      if (!await port.writeBytesFromUint8List(bytes, timeout: 5000)) {
        throw StateError('The printer did not accept all receipt bytes.');
      }
    } else {
      await _printer.writeBytes(bytes);
    }
  }

  /// XP-80T implements the ESC/POS `DLE EOT 4` real-time paper status.
  /// A null result means that the selected connection does not return status;
  /// in that case the printer's own buffer continues to control paper-out.
  Future<bool?> _paperIsOut() async {
    final read = _paperOutOverride;
    if (read != null) return read();
    if (!Platform.isWindows) return null;
    final port = _windowsPort;
    if (port == null || !port.isOpened) return null;
    try {
      final accepted = await port.writeBytesFromUint8List(
        Uint8List.fromList(const [0x10, 0x04, 0x04]),
        timeout: 1000,
      );
      if (!accepted) return null;
      final response = await port.readBytes(
        1,
        timeout: const Duration(milliseconds: 500),
      );
      if (response.isEmpty) return null;
      return xp80PaperIsOut(response.last);
    } catch (_) {
      return null;
    }
  }

  static bool xp80PaperIsOut(int status) => (status & 0x60) != 0;

  Future<void> _waitForPaper() async {
    while (await isConnected) {
      final paperOut = await _paperIsOut();
      if (paperOut != true) return;
      await _delay(const Duration(seconds: 1));
    }
    throw StateError(
      'Printer disconnected while waiting for a new paper roll.',
    );
  }

  /// Sends one already-rendered print job. If paper finishes during the job,
  /// the saved bytes are sent again after a new roll is installed. This retry
  /// never calls checkout or writes another order to the database.
  Future<void> _writeWithPaperRecovery(Uint8List bytes) async {
    if (await _paperIsOut() == true) await _waitForPaper();
    await _write(bytes);

    // Watch while the XP-80T consumes the buffered job. Longer raster/logo
    // receipts receive a longer observation window. If this connection does
    // not support status replies, leave recovery to the printer's own buffer.
    final observationMs = (750 + bytes.length ~/ 2).clamp(1000, 6000);
    var observedMs = 0;
    var paperOut = false;
    while (observedMs < observationMs) {
      await _delay(const Duration(milliseconds: 250));
      observedMs += 250;
      final status = await _paperIsOut();
      if (status == null) return;
      if (status) {
        paperOut = true;
        break;
      }
    }
    if (!paperOut) return;

    await _waitForPaper();
    // The first copy is incomplete. Re-send the exact same rendered receipt,
    // producing one complete copy without creating another sale.
    await _delay(const Duration(milliseconds: 500));
    await _write(bytes);
  }

  Future<void> printTestPage() async {
    if (!await isConnected) throw StateError('Connect the printer first.');
    final generator = Generator(PaperSize.mm80, await CapabilityProfile.load());
    await _write(
      Uint8List.fromList([
        ...generator.text(
          'Thal Arana POS',
          styles: const PosStyles(align: PosAlign.center, bold: true),
        ),
        ...generator.text(
          'Bluetooth printer test',
          styles: const PosStyles(align: PosAlign.center),
        ),
        ...generator.text(
          sriLankaDateTime(DateTime.now()),
          styles: const PosStyles(align: PosAlign.center),
        ),
        ...generator.feed(3),
        ...generator.cut(),
      ]),
    );
  }

  /// Pulses the printer's drawer kick on pin 2. The drawer must be wired to
  /// the printer and support this pulse; Bluetooth receipt printing alone
  /// does not prove that the physical drawer is connected.
  Future<void> openCashDrawer() async {
    if (!await isConnected) {
      throw StateError('Connect the receipt printer first.');
    }
    if (Platform.isWindows) {
      await _write(Uint8List.fromList([0x1b, 0x70, 0x00, 0x19, 0x19]));
    } else {
      await _printer.drawerPin2();
    }
  }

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
  }) => _printReceipt(
    orderNumber: orderNumber,
    orderLabel: orderLabel,
    dateTime: dateTime,
    lines: lines,
    total: total,
    orderType: orderType,
    discount: discount,
    paymentMethod: paymentMethod,
    subtotal: subtotal,
    cashReceived: cashReceived,
    receiptSettings: receiptSettings,
    printKotAlso: printKotAlso,
  );

  Future<void> printInvoice({
    required int orderNumber,
    required DateTime dateTime,
    required List<ReceiptLine> lines,
    required double total,
    required double subtotal,
    required double discount,
    required String orderType,
    required String paymentMethod,
    String? invoiceNumber,
    String? customerName,
    String? customerContact,
    String? dueDate,
    String? invoiceNote,
    String? paymentStatus,
    double? cashReceived,
    bool printKotAlso = false,
  }) => _printReceipt(
    orderNumber: orderNumber,
    dateTime: dateTime,
    lines: lines,
    total: total,
    subtotal: subtotal,
    discount: discount,
    orderType: orderType,
    paymentMethod: paymentMethod,
    cashReceived: cashReceived,
    invoiceNumber: invoiceNumber,
    customerName: customerName,
    customerContact: customerContact,
    dueDate: dueDate,
    invoiceNote: invoiceNote,
    paymentStatus: paymentStatus,
    printKotAlso: printKotAlso,
  );

  Future<void> _printReceipt({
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
    String? invoiceNumber,
    String? customerName,
    String? customerContact,
    String? dueDate,
    String? invoiceNote,
    String? paymentStatus,
  }) async {
    if (_writing) {
      throw StateError('Printer is busy. Wait before printing again.');
    }
    _writing = true;
    try {
      if (!await isConnected) {
        throw StateError('Connect a paired printer first.');
      }
      final settings = receiptSettings ?? await _settingsRepository.load();
      final bytes = await buildReceiptBytes(
        orderNumber: orderNumber,
        orderLabel: orderLabel,
        dateTime: dateTime,
        lines: lines,
        total: total,
        orderType: orderType,
        discount: discount,
        paymentMethod: paymentMethod,
        subtotal: subtotal,
        cashReceived: cashReceived,
        receiptSettings: settings,
        invoiceNumber: invoiceNumber,
        customerName: customerName,
        customerContact: customerContact,
        dueDate: dueDate,
        invoiceNote: invoiceNote,
        paymentStatus: paymentStatus,
      );
      if (printKotAlso && settings.printKot) {
        final kotBytes = await buildKotBytes(
          orderNumber: orderNumber,
          orderLabel: orderLabel,
          dateTime: dateTime,
          lines: lines,
          orderType: orderType,
          receiptSettings: settings,
        );
        // Send receipt + KOT as one ordered printer job. Bluetooth printers
        // then start the KOT immediately after the receipt cut instead of
        // waiting for a second transport write and status observation.
        await _writeWithPaperRecovery(
          Uint8List.fromList([...bytes, ...kotBytes]),
        );
      } else {
        await _writeWithPaperRecovery(bytes);
      }
    } finally {
      _writing = false;
    }
  }

  Future<void> printKot({
    required int orderNumber,
    String? orderLabel,
    required DateTime dateTime,
    required List<ReceiptLine> lines,
    String orderType = 'takeaway',
    ReceiptSettings? receiptSettings,
  }) async {
    if (_writing) {
      throw StateError('Printer is busy. Wait before printing again.');
    }
    _writing = true;
    try {
      if (!await isConnected) {
        throw StateError('Connect a paired printer first.');
      }
      final bytes = await buildKotBytes(
        orderNumber: orderNumber,
        orderLabel: orderLabel,
        dateTime: dateTime,
        lines: lines,
        orderType: orderType,
        receiptSettings: receiptSettings,
      );
      await _writeWithPaperRecovery(bytes);
    } finally {
      _writing = false;
    }
  }

  Future<void> printOrderReceipt(
    OrderReceipt receipt, {
    bool printKot = true,
  }) async {
    if (!receipt.canReprint) {
      throw StateError(
        'Receipt lines are missing or totals do not match. Check receipt read permissions.',
      );
    }
    final lines = receipt.lines
        .map(
          (l) => ReceiptLine(
            l.name,
            l.quantity,
            l.unitCents / 100,
            storedSubtotal: l.subtotalCents / 100,
            modifiers: l.modifiers,
            modifiersPerItem: l.modifiersArePerItem,
          ),
        )
        .toList();
    if (receipt.order.isCustomerInvoice) {
      await printInvoice(
        orderNumber: receipt.order.number,
        dateTime: receipt.order.createdAt,
        lines: lines,
        total: receipt.order.totalCents / 100,
        discount: receipt.order.discountCents / 100,
        subtotal: receipt.subtotalCents / 100,
        orderType: receipt.order.type,
        paymentMethod: receipt.order.payment,
        invoiceNumber: receipt.order.invoiceNumber,
        customerName: receipt.order.customerName,
        customerContact: receipt.order.customerContact,
        dueDate: receipt.order.dueDate,
        invoiceNote: receipt.order.invoiceNote,
        paymentStatus: 'PAID',
      );
    } else {
      await printReceipt(
        orderNumber: receipt.order.number,
        orderLabel: receipt.order.isPendingSync
            ? 'LOCAL-${receipt.order.number.abs()} - PENDING SYNC'
            : null,
        dateTime: receipt.order.createdAt,
        lines: lines,
        total: receipt.order.totalCents / 100,
        discount: receipt.order.discountCents / 100,
        subtotal: receipt.subtotalCents / 100,
        orderType: receipt.order.type,
        paymentMethod: receipt.order.payment,
        cashReceived: receipt.order.cashReceivedCents == null
            ? null
            : receipt.order.cashReceivedCents! / 100,
        printKotAlso: printKot,
      );
    }
  }

  Future<void> printOrderKot(OrderReceipt receipt) async {
    if (!receipt.canReprint) {
      throw StateError('Receipt lines are missing or totals do not match.');
    }
    await printKot(
      orderNumber: receipt.order.number,
      orderLabel: receipt.order.isPendingSync
          ? 'LOCAL-${receipt.order.number.abs()} - PENDING SYNC'
          : null,
      dateTime: receipt.order.createdAt,
      lines: receipt.lines
          .map(
            (l) => ReceiptLine(
              l.name,
              l.quantity,
              l.unitCents / 100,
              storedSubtotal: l.subtotalCents / 100,
              modifiers: l.modifiers,
              modifiersPerItem: l.modifiersArePerItem,
            ),
          )
          .toList(),
      orderType: receipt.order.type,
    );
  }

  Future<Uint8List> buildKotBytes({
    required int orderNumber,
    String? orderLabel,
    required DateTime dateTime,
    required List<ReceiptLine> lines,
    String orderType = 'takeaway',
    ReceiptSettings? receiptSettings,
  }) async {
    final settings = receiptSettings ?? await _settingsRepository.load();
    final generator = Generator(PaperSize.mm80, await CapabilityProfile.load());
    final bytes = <int>[];

    // Header - Cook / Kitchen token
    bytes.addAll(
      generator.text(
        _safe(
          settings.kotTitle.isEmpty ? 'KITCHEN ORDER (KOT)' : settings.kotTitle,
        ),
        styles: const PosStyles(
          align: PosAlign.center,
          bold: true,
          height: PosTextSize.size2,
          width: PosTextSize.size2,
        ),
      ),
    );
    bytes.addAll(
      generator.text(
        orderLabel ?? 'Order #$orderNumber',
        styles: const PosStyles(
          align: PosAlign.center,
          bold: true,
          height: PosTextSize.size2,
          width: PosTextSize.size1,
        ),
      ),
    );
    bytes.addAll(
      generator.text(
        sriLankaDateTime(dateTime),
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    bytes.addAll(generator.hr());
    bytes.addAll(
      generator.text(
        'Order Type: ${orderType.toUpperCase()}',
        styles: const PosStyles(
          bold: true,
          height: PosTextSize.size1,
          width: PosTextSize.size1,
        ),
      ),
    );
    bytes.addAll(generator.hr());

    // Kitchen items table header
    bytes.addAll(
      generator.row([
        PosColumn(text: 'QTY', width: 2, styles: const PosStyles(bold: true)),
        PosColumn(
          text: 'ITEM / PREPARATION',
          width: 10,
          styles: const PosStyles(bold: true),
        ),
      ]),
    );
    bytes.addAll(generator.hr());

    // Print items in sequence for the cook
    var itemIndex = 0;
    for (final line in lines) {
      itemIndex++;
      bytes.addAll(
        generator.row([
          PosColumn(
            text: '${line.quantity}x',
            width: 2,
            styles: const PosStyles(
              bold: true,
              height: PosTextSize.size2,
              width: PosTextSize.size2,
            ),
          ),
          PosColumn(
            text: '$itemIndex. ${_safe(line.name)}',
            width: 10,
            styles: const PosStyles(
              bold: true,
              height: PosTextSize.size1,
              width: PosTextSize.size1,
            ),
          ),
        ]),
      );
      for (final modifier in line.modifiers) {
        final count =
            modifier.quantity * (line.modifiersPerItem ? line.quantity : 1);
        bytes.addAll(
          generator.row([
            PosColumn(text: '', width: 2),
            PosColumn(
              text: '   >> ${_safe(modifier.name)} x$count',
              width: 10,
              styles: const PosStyles(bold: true),
            ),
          ]),
        );
      }
      bytes.addAll(generator.feed(1));
    }

    bytes.addAll(generator.hr());
    final totalItems = lines.fold<int>(0, (sum, l) => sum + l.quantity);
    bytes.addAll(
      generator.text(
        'Total items: $totalItems',
        styles: const PosStyles(bold: true, align: PosAlign.right),
      ),
    );

    if (settings.kotNotes.trim().isNotEmpty) {
      bytes.addAll(generator.feed(1));
      bytes.addAll(
        generator.text(
          _safe(settings.kotNotes),
          styles: const PosStyles(align: PosAlign.center),
        ),
      );
    }

    bytes.addAll(generator.feed(3));
    bytes.addAll(generator.cut());
    return Uint8List.fromList(bytes);
  }

  Future<Uint8List> buildReceiptBytes({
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
    String? invoiceNumber,
    String? customerName,
    String? customerContact,
    String? dueDate,
    String? invoiceNote,
    String? paymentStatus,
  }) async {
    final settings = receiptSettings ?? await _settingsRepository.load();
    final generator = Generator(PaperSize.mm80, await CapabilityProfile.load());
    final bytes = <int>[];
    if (settings.showLogo) {
      final image = await _receiptLogo();
      bytes.addAll(generator.imageRaster(image));
      // Keep the business name visually separate from the logo.
      bytes.addAll(generator.feed(1));
    }
    bytes.addAll(
      generator.text(
        _safe(settings.storeName),
        styles: const PosStyles(
          align: PosAlign.center,
          bold: true,
          height: PosTextSize.size2,
          width: PosTextSize.size2,
        ),
      ),
    );
    for (final text in [settings.address, settings.phone, settings.header]) {
      if (text.trim().isNotEmpty) {
        bytes.addAll(
          generator.text(
            _safe(text),
            styles: const PosStyles(align: PosAlign.center),
          ),
        );
      }
    }
    bytes.addAll(
      generator.text(
        invoiceNumber == null
            ? (orderLabel ?? 'Order #$orderNumber')
            : 'INVOICE',
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    if (invoiceNumber != null) {
      bytes.addAll(
        generator.text(
          _safe(invoiceNumber),
          styles: const PosStyles(align: PosAlign.center, bold: true),
        ),
      );
    }
    bytes.addAll(
      generator.text(
        sriLankaDateTime(dateTime),
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    bytes.addAll(generator.hr());
    for (final detail in [
      if ((customerName ?? '').trim().isNotEmpty)
        'Customer: ${_safe(customerName!)}',
      if ((customerContact ?? '').trim().isNotEmpty)
        'Contact: ${_safe(customerContact!)}',
      if ((dueDate ?? '').trim().isNotEmpty) 'Due date: ${_safe(dueDate!)}',
      if ((paymentStatus ?? '').trim().isNotEmpty)
        'Status: ${_safe(paymentStatus!)}',
      if ((invoiceNote ?? '').trim().isNotEmpty) 'Note: ${_safe(invoiceNote!)}',
    ]) {
      bytes.addAll(generator.text(detail));
    }
    if (invoiceNumber != null) bytes.addAll(generator.hr());
    bytes.addAll(generator.text('Order type: ${orderType.toUpperCase()}'));
    if (paymentMethod != 'pending') {
      bytes.addAll(generator.text('Payment: ${paymentMethod.toUpperCase()}'));
    }
    if (settings.layout == ReceiptLayout.itemized) {
      bytes.addAll(
        generator.row([
          PosColumn(text: 'NO ITEM', width: 5),
          PosColumn(
            text: 'QTY',
            width: 1,
            styles: const PosStyles(align: PosAlign.right),
          ),
          PosColumn(
            text: 'PRICE',
            width: 3,
            styles: const PosStyles(align: PosAlign.right),
          ),
          PosColumn(
            text: 'AMOUNT',
            width: 3,
            styles: const PosStyles(align: PosAlign.right),
          ),
        ]),
      );
      bytes.addAll(generator.hr());
    }
    var itemNumber = 0;
    for (final line in lines) {
      itemNumber++;
      bytes.addAll(
        generator.text(
          settings.layout == ReceiptLayout.itemized
              ? '$itemNumber  ${_safe(line.name)}'
              : _safe(line.name),
        ),
      );
      bytes.addAll(
        settings.layout == ReceiptLayout.itemized
            ? generator.row([
                PosColumn(text: '', width: 5),
                PosColumn(
                  text: '${line.quantity}',
                  width: 1,
                  styles: const PosStyles(align: PosAlign.right),
                ),
                PosColumn(
                  text: line.unitPrice.toStringAsFixed(2),
                  width: 3,
                  styles: const PosStyles(align: PosAlign.right),
                ),
                PosColumn(
                  text: (line.quantity * line.unitPrice).toStringAsFixed(2),
                  width: 3,
                  styles: const PosStyles(align: PosAlign.right),
                ),
              ])
            : _amountRow(
                generator,
                '${line.quantity} x ${line.unitPrice.toStringAsFixed(2)}',
                line.quantity * line.unitPrice,
              ),
      );
      for (final modifier in line.modifiers) {
        final count =
            modifier.quantity * (line.modifiersPerItem ? line.quantity : 1);
        bytes.addAll(
          _amountRow(
            generator,
            '  + ${_safe(modifier.name)} x$count',
            modifier.unitCents * count / 100,
          ),
        );
      }
    }
    bytes.addAll(generator.hr());
    bytes.addAll(
      _amountRow(generator, 'Sub Total', subtotal ?? total + discount),
    );
    bytes.addAll(
      _amountRow(generator, 'Discount', discount == 0 ? 0 : -discount),
    );
    bytes.addAll(
      _amountRow(
        generator,
        settings.layout == ReceiptLayout.itemized ? 'NET TOTAL' : 'TOTAL',
        total,
        bold: true,
      ),
    );
    if (paymentMethod == 'cash' && cashReceived != null) {
      bytes.addAll(_amountRow(generator, 'Cash received', cashReceived));
      bytes.addAll(_amountRow(generator, 'Change', cashReceived - total));
    }
    bytes.addAll(generator.feed(2));
    bytes.addAll(
      generator.text(
        _safe(settings.footer),
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    bytes.addAll(generator.feed(1));
    bytes.addAll(
      generator.text(
        softwareAttributionText,
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    bytes.addAll(generator.feed(3));
    bytes.addAll(generator.cut());
    return Uint8List.fromList(bytes);
  }

  static String _safe(String value) =>
      value.replaceAll(RegExp(r'[\r\n\t\x00-\x1f]'), ' ').trim();

  List<int> _amountRow(
    Generator generator,
    String label,
    double amount, {
    bool bold = false,
  }) => generator.row([
    PosColumn(
      text: label,
      width: 9,
      styles: PosStyles(bold: bold),
    ),
    PosColumn(
      text: amount.toStringAsFixed(2),
      width: 3,
      styles: PosStyles(align: PosAlign.right, bold: bold),
    ),
  ]);

  Future<img.Image> _receiptLogo() async {
    final data = await rootBundle.load('assets/branding/thalarana_logo.jpg');
    final decoded = img.decodeImage(data.buffer.asUint8List());
    if (decoded == null) throw StateError('Receipt logo could not be decoded.');
    final cropped = img.copyCrop(decoded, 16, 105, 870, 870);
    final resized = img.copyResize(cropped, width: 192, height: 192);
    final radius = 95 * 95;
    for (var y = 0; y < 192; y++) {
      for (var x = 0; x < 192; x++) {
        final dx = x - 96;
        final dy = y - 96;
        if (dx * dx + dy * dy > radius) {
          resized.setPixelRgba(x, y, 255, 255, 255);
        }
      }
    }
    return resized;
  }
}
