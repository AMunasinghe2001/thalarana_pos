import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/presentation/business_time.dart';
import '../../accounts/data/business_report.dart';
import '../../printer/data/printer_service.dart';
import '../../printer/presentation/printer_setup_dialog.dart';
import '../data/order_history_repository.dart';

class OrderDetailDialog extends StatefulWidget {
  const OrderDetailDialog({
    super.key,
    required this.orderId,
    required this.repository,
    this.printer,
  });
  final String orderId;
  final OrderHistoryRepository repository;
  final PrinterService? printer;
  @override
  State<OrderDetailDialog> createState() => _OrderDetailDialogState();
}

class _OrderDetailDialogState extends State<OrderDetailDialog> {
  late final _printer = widget.printer ?? PrinterService();
  OrderReceipt? _receipt;
  bool _loading = true, _printing = false;
  String? _error, _printMessage;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final receipt = await widget.repository.receipt(id: widget.orderId);
      if (mounted) setState(() => _receipt = receipt);
    } catch (e) {
      if (mounted) setState(() => _error = historyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reprint() async {
    if (_printing || _receipt == null || !_receipt!.canReprint) return;
    setState(() {
      _printing = true;
      _printMessage = null;
    });
    try {
      await _printer.printOrderReceipt(_receipt!);
      if (mounted) {
        setState(
          () => _printMessage =
              'Receipt sent to printer. No sale or stock was changed.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _printMessage =
              'Could not confirm printing. Check the connection/paper before retrying to avoid an extra copy.',
        );
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Widget _amount(String label, int cents, {bool total = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(
          money(cents),
          style: TextStyle(
            fontSize: total ? 21 : 14,
            fontWeight: FontWeight.w700,
            color: total ? AppTheme.posGreen : null,
          ),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.pos,
    child: AlertDialog(
      title: Text(
        _receipt == null
            ? 'Order details'
            : 'Receipt #${_receipt!.order.number}',
      ),
      content: SizedBox(
        width: 580,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .62,
          ),
          child: _loading
              ? const SizedBox(
                  height: 120,
                  child: Center(child: CircularProgressIndicator()),
                )
              : _error != null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!),
                    TextButton(onPressed: _load, child: const Text('Retry')),
                  ],
                )
              : SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Order ID: ${_receipt!.order.id}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF99A69B),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${sriLankaDateTime(_receipt!.order.createdAt)} · Sri Lanka',
                      ),
                      Text(
                        '${_receipt!.order.type.toUpperCase()} · ${_receipt!.order.payment.toUpperCase()}',
                      ),
                      if (_receipt!.hasLegacyNames)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Text(
                            'Legacy receipt: original prices are retained; item names use the current menu and line ordering may differ.',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.orangeAccent,
                            ),
                          ),
                        ),
                      const Divider(height: 28),
                      ..._receipt!.lines.map(
                        (line) => Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                line.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${line.quantity} × ${money(line.unitCents)}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF99A69B),
                                      ),
                                    ),
                                  ),
                                  Text(money(line.subtotalCents)),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(),
                      _amount(
                        'Subtotal',
                        _receipt!.order.totalCents +
                            _receipt!.order.discountCents,
                      ),
                      _amount('Discount', _receipt!.order.discountCents),
                      _amount(
                        'Grand total',
                        _receipt!.order.totalCents,
                        total: true,
                      ),
                      if (!_receipt!.canReprint)
                        const Text(
                          'Receipt lines are missing or do not match the stored total. Reprint is disabled; check order_items read permissions.',
                          style: TextStyle(color: Colors.orangeAccent),
                        ),
                      if (_printMessage != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            _printMessage!,
                            style: const TextStyle(color: Color(0xFFFFD6AA)),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        TextButton.icon(
          onPressed: _printing
              ? null
              : () => showPrinterSetupDialog(context, _printer),
          icon: const Icon(Icons.bluetooth),
          label: const Text('Printer'),
        ),
        FilledButton.icon(
          onPressed: _loading || _printing || _receipt?.canReprint != true
              ? null
              : _reprint,
          icon: const Icon(Icons.print_outlined),
          label: Text(_printing ? 'Sending…' : 'Reprint Receipt'),
        ),
      ],
    ),
  );
}
