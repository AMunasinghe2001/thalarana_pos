import 'dart:io';
import 'dart:typed_data';
import 'package:blue_thermal_printer/blue_thermal_printer.dart';
import 'package:esc_pos_utils/esc_pos_utils.dart';
import 'package:serial_port_win32/serial_port_win32.dart' as windows_serial;
import '../../../core/presentation/business_time.dart';
import '../../orders/data/order_history_repository.dart';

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
    _windowsPort?.close();
    final port = windows_serial.SerialPort(
      portName,
      openNow: false,
      BaudRate: 9600,
      ByteSize: 8,
    );
    await port.open();
    _windowsPort = port;
  }

  Future<void> disconnect() async {
    if (Platform.isWindows) {
      _windowsPort?.close();
      _windowsPort = null;
    } else {
      await _printer.disconnect();
    }
  }

  Future<bool> get isConnected async => Platform.isWindows
      ? (_windowsPort?.isOpened ?? false)
      : (await _printer.isConnected ?? false);

  Future<void> _write(Uint8List bytes) async {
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

  Future<void> printTestPage() async {
    if (!await isConnected) throw StateError('Connect the printer first.');
    final generator = Generator(PaperSize.mm80, await CapabilityProfile.load());
    await _write(
      Uint8List.fromList([
        ...generator.text(
          'Thalarana POS',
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
  }) async {
    if (_writing) {
      throw StateError('Printer is busy. Wait before printing again.');
    }
    _writing = true;
    try {
      if (!await isConnected) {
        throw StateError('Connect a paired printer first.');
      }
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
      );
      await _write(bytes);
    } finally {
      _writing = false;
    }
  }

  Future<void> printOrderReceipt(OrderReceipt receipt) async {
    if (!receipt.canReprint) {
      throw StateError(
        'Receipt lines are missing or totals do not match. Check receipt read permissions.',
      );
    }
    await printReceipt(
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
      total: receipt.order.totalCents / 100,
      discount: receipt.order.discountCents / 100,
      subtotal: receipt.subtotalCents / 100,
      orderType: receipt.order.type,
      paymentMethod: receipt.order.payment,
      cashReceived: receipt.order.cashReceivedCents == null
          ? null
          : receipt.order.cashReceivedCents! / 100,
    );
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
  }) async {
    final generator = Generator(PaperSize.mm80, await CapabilityProfile.load());
    final bytes = <int>[];
    bytes.addAll(
      generator.text(
        'Thalarana Restaurant',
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
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    bytes.addAll(
      generator.text(
        sriLankaDateTime(dateTime),
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    bytes.addAll(generator.text('--------------------------------'));
    bytes.addAll(generator.text('Order type: ${orderType.toUpperCase()}'));
    bytes.addAll(generator.text('Payment: ${paymentMethod.toUpperCase()}'));
    for (final line in lines) {
      bytes.addAll(generator.text(line.name));
      bytes.addAll(
        generator.row([
          PosColumn(
            text: '${line.quantity} x ${line.unitPrice.toStringAsFixed(2)}',
            width: 8,
          ),
          PosColumn(
            // Modifier prices are itemized below, so this is only the base item.
            text: (line.quantity * line.unitPrice).toStringAsFixed(2),
            width: 4,
            styles: const PosStyles(align: PosAlign.right),
          ),
        ]),
      );
      for (final modifier in line.modifiers) {
        bytes.addAll(
          generator.row([
            PosColumn(
              text:
                  '  + ${modifier.name} x${modifier.quantity * (line.modifiersPerItem ? line.quantity : 1)}',
              width: 8,
            ),
            PosColumn(
              text:
                  (modifier.unitCents *
                          modifier.quantity *
                          (line.modifiersPerItem ? line.quantity : 1) /
                          100)
                      .toStringAsFixed(2),
              width: 4,
              styles: const PosStyles(align: PosAlign.right),
            ),
          ]),
        );
      }
    }
    bytes.addAll(generator.text('--------------------------------'));
    bytes.addAll(
      generator.text(
        'Subtotal: ${(subtotal ?? total + discount).toStringAsFixed(2)}',
      ),
    );
    bytes.addAll(generator.text('Discount: ${discount.toStringAsFixed(2)}'));
    bytes.addAll(
      generator.row([
        PosColumn(text: 'TOTAL', width: 6, styles: const PosStyles(bold: true)),
        PosColumn(
          text: total.toStringAsFixed(2),
          width: 6,
          styles: const PosStyles(align: PosAlign.right, bold: true),
        ),
      ]),
    );
    if (paymentMethod == 'cash' && cashReceived != null) {
      bytes.addAll(
        generator.text('Cash received: ${cashReceived.toStringAsFixed(2)}'),
      );
      bytes.addAll(
        generator.text('Change: ${(cashReceived - total).toStringAsFixed(2)}'),
      );
    }
    bytes.addAll(generator.feed(2));
    bytes.addAll(
      generator.text(
        'Thank you, come again!',
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    bytes.addAll(generator.feed(3));
    bytes.addAll(generator.cut());
    return Uint8List.fromList(bytes);
  }
}
