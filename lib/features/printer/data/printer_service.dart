import 'dart:typed_data';
import 'package:blue_thermal_printer/blue_thermal_printer.dart';
import 'package:esc_pos_utils/esc_pos_utils.dart';

class ReceiptLine {
  const ReceiptLine(this.name, this.quantity, this.unitPrice);
  final String name;
  final int quantity;
  final double unitPrice;
  double get subtotal => quantity * unitPrice;
}

class PrinterService {
  final BlueThermalPrinter _printer = BlueThermalPrinter.instance;
  Future<List<BluetoothDevice>> pairedDevices() => _printer.getBondedDevices();
  Future<void> connect(BluetoothDevice device) async =>
      _printer.connect(device);
  Future<void> disconnect() async => _printer.disconnect();
  Future<bool> get isConnected async => await _printer.isConnected ?? false;

  Future<void> printReceipt({
    required int orderNumber,
    required DateTime dateTime,
    required List<ReceiptLine> lines,
    required double total,
    String orderType = 'takeaway',
    double discount = 0,
  }) async {
    if (!await isConnected) throw StateError('Connect a paired printer first.');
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
        'Order #$orderNumber',
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    bytes.addAll(
      generator.text(
        dateTime.toLocal().toString().substring(0, 16),
        styles: const PosStyles(align: PosAlign.center),
      ),
    );
    bytes.addAll(generator.text('--------------------------------'));
    bytes.addAll(generator.text('Order type: ${orderType.toUpperCase()}'));
    for (final line in lines) {
      bytes.addAll(generator.text(line.name));
      bytes.addAll(
        generator.row([
          PosColumn(
            text: '${line.quantity} x ${line.unitPrice.toStringAsFixed(2)}',
            width: 8,
          ),
          PosColumn(
            text: line.subtotal.toStringAsFixed(2),
            width: 4,
            styles: const PosStyles(align: PosAlign.right),
          ),
        ]),
      );
    }
    bytes.addAll(generator.text('--------------------------------'));
    bytes.addAll(
      generator.text('Subtotal: ${(total + discount).toStringAsFixed(2)}'),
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
    await _printer.writeBytes(Uint8List.fromList(bytes));
  }
}
