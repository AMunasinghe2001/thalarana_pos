import 'dart:typed_data';
import 'package:blue_thermal_printer/blue_thermal_printer.dart';
import 'package:esc_pos_utils/esc_pos_utils.dart';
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
  final BlueThermalPrinter _printer = BlueThermalPrinter.instance;
  Future<List<BluetoothDevice>> pairedDevices() => _printer.getBondedDevices();
  Future<void> connect(BluetoothDevice device) async =>
      _printer.connect(device);
  Future<void> disconnect() async => _printer.disconnect();
  Future<bool> get isConnected async => await _printer.isConnected ?? false;

  /// Pulses the printer's drawer kick on pin 2. The drawer must be wired to
  /// the printer and support this pulse; Bluetooth receipt printing alone
  /// does not prove that the physical drawer is connected.
  Future<void> openCashDrawer() async {
    if (!await isConnected) {
      throw StateError('Connect the receipt printer first.');
    }
    await _printer.drawerPin2();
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
      );
      await _printer.writeBytes(bytes);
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
  }) async {
    final generator = Generator(PaperSize.mm80, await CapabilityProfile.load());
    final bytes = <int>[];
    bytes.addAll(
      generator.text(
        'Thalarana Rice & Koththu',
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
