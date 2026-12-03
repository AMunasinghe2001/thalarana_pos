import 'package:flutter/material.dart';
import '../../../core/data/app_data_sync.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/admin_passcode_dialog.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../../../core/presentation/business_time.dart';
import '../../accounts/data/business_report.dart';
import '../../printer/data/printer_service.dart';
import '../../printer/presentation/printer_setup_dialog.dart';
import '../../pos/data/repositories/menu_repository.dart';
import '../../pos/data/repositories/order_repository.dart';
import '../data/order_history_repository.dart';
import 'order_correction_page.dart';
import 'order_change_history.dart';

class OrderDetailDialog extends StatefulWidget {
  const OrderDetailDialog({
    super.key,
    required this.orderId,
    required this.repository,
    this.printer,
    this.onCorrected,
    this.menuRepository,
    this.orderRepository,
  });
  final String orderId;
  final OrderHistoryRepository repository;
  final PrinterService? printer;
  final VoidCallback? onCorrected;
  final MenuRepository? menuRepository;
  final OrderRepository? orderRepository;
  @override
  State<OrderDetailDialog> createState() => _OrderDetailDialogState();
}

class _OrderDetailDialogState extends State<OrderDetailDialog> {
  late final AppAutoRefresh _autoRefresh;
  late final _printer = widget.printer ?? PrinterService();
  OrderReceipt? _receipt;
  List<Map<String, dynamic>> _unpaidEdits = const [];
  List<Map<String, dynamic>> _paidCorrections = const [];
  bool _loading = true, _printing = false;
  bool _correcting = false, _voiding = false;
  String? _error, _printMessage;
  @override
  void initState() {
    super.initState();
    _autoRefresh = AppAutoRefresh(
      areas: {AppDataArea.orders},
      refresh: () => _load(preserveReceipt: true),
      canRefresh: () => mounted && !_printing && !_correcting,
      canPoll: () => mounted && !_loading && !_printing && !_correcting,
    );
    _load();
  }

  @override
  void dispose() {
    _autoRefresh.dispose();
    super.dispose();
  }

  Future<void> _load({bool preserveReceipt = false}) async {
    setState(() {
      // Keep the existing receipt visible, but use _loading to prevent overlapping polls.
      _loading = true;
      if (!preserveReceipt || _receipt == null) _error = null;
    });
    try {
      final receipt = await widget.repository.receipt(id: widget.orderId);
      List<Map<String, dynamic>> edits = const [];
      List<Map<String, dynamic>> corrections = const [];
      try {
        edits = await widget.repository.unpaidEdits(receipt.order.number);
      } catch (_) {
        // Older installations may not have the unpaid audit migration yet.
      }
      try {
        corrections = await widget.repository.paidCorrections(
          widget.orderId,
          receipt,
        );
      } catch (_) {
        // Keep the receipt available if correction history access is missing.
      }
      if (mounted) {
        setState(() {
          _receipt = receipt;
          _unpaidEdits = edits;
          _paidCorrections = corrections;
        });
      }
    } catch (e) {
      if (mounted && _receipt == null) {
        setState(() => _error = historyError(e));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reprintKot() async {
    if (_printing || _receipt == null || !_receipt!.canReprint) return;
    setState(() {
      _printing = true;
      _printMessage = null;
    });
    try {
      await _printer.printOrderKot(_receipt!);
      if (mounted) {
        setState(() => _printMessage = 'Kitchen token (KOT) sent to printer.');
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _printMessage =
              'Could not confirm KOT printing. Check printer connection.',
        );
      }
    } finally {
      if (mounted) setState(() => _printing = false);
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
              'Receipt and kitchen token sent to printer. No sale or stock was changed.',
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

  Future<void> _correct() async {
    final receipt = _receipt;
    if (_correcting ||
        receipt == null ||
        !receipt.canReprint ||
        receipt.lines.any((line) => line.itemId == null)) {
      return;
    }
    final allowed = await showAdminPasscodeDialog(context);
    if (!mounted || !allowed) return;
    setState(() => _correcting = true);
    try {
      final outcome = await Navigator.of(context).push<OrderCorrectionOutcome>(
        MaterialPageRoute(
          builder: (_) => OrderCorrectionPage(
            receipt: receipt,
            menuRepository:
                widget.menuRepository ??
                MenuRepository(widget.repository.client),
            orderRepository:
                widget.orderRepository ??
                OrderRepository(widget.repository.client),
            receiptRepository: widget.repository,
            printer: _printer,
          ),
        ),
      );
      if (!mounted || outcome == null) return;
      if (outcome.saved) {
        widget.onCorrected?.call();
        // The receipt is reloaded before returning so a root-level detail
        // route (for example in a widget test) cannot keep a stale copy.
        await _load();
      }
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    } finally {
      if (mounted) setState(() => _correcting = false);
    }
  }

  Future<void> _voidOrder() async {
    final receipt = _receipt;
    if (_voiding || _correcting || _printing || receipt == null) return;
    final reasonController = TextEditingController();
    var restock = false;
    final request = await showPosDialog<_VoidRequest>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          scrollable: true,
          title: PosDialogHeader(
            icon: Icons.block_outlined,
            title: 'Void bill ${receipt.order.displayNumber}?',
            subtitle: 'Record a reason for the audit log',
            accent: Colors.orangeAccent,
            onClose: () => Navigator.pop(dialogContext),
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'The bill will remain in the audit log and be excluded from sales totals. Enter a reason.',
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: reasonController,
                  autofocus: true,
                  maxLength: 240,
                  minLines: 2,
                  maxLines: 3,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Cancellation reason',
                    hintText:
                        'For example: customer changed order before preparation',
                  ),
                ),
                CheckboxListTile(
                  value: restock,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Return sealed tracked goods to stock'),
                  subtitle: const Text(
                    'Only select this for unopened drinks or cigarettes that can be sold again. Prepared food is never returned to stock.',
                    style: TextStyle(fontSize: 12),
                  ),
                  onChanged: (value) =>
                      setDialogState(() => restock = value ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Keep bill'),
            ),
            FilledButton.icon(
              onPressed: reasonController.text.trim().length < 3
                  ? null
                  : () => Navigator.pop(
                      dialogContext,
                      _VoidRequest(reasonController.text.trim(), restock),
                    ),
              icon: const Icon(Icons.block_outlined),
              label: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
    reasonController.dispose();
    if (!mounted || request == null) return;
    final allowed = await showAdminPasscodeDialog(context);
    if (!mounted || !allowed) return;
    setState(() => _voiding = true);
    try {
      await widget.repository.voidOrder(
        orderId: receipt.order.id,
        reason: request.reason,
        restockTrackedStock: request.restockTrackedStock,
      );
      widget.onCorrected?.call();
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() => _printMessage = 'Bill was not voided: $error');
      }
    } finally {
      if (mounted) setState(() => _voiding = false);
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
            color: total ? PosPalette.of(context).accent : null,
          ),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context),
    child: AlertDialog(
      scrollable: true,
      title: PosDialogHeader(
        icon: Icons.receipt_long_outlined,
        title: _receipt == null
            ? 'Order details'
            : 'Receipt ${_receipt!.order.displayNumber}',
        subtitle: 'Items, payment and receipt actions',
        onClose: () => Navigator.pop(context),
      ),
      content: SizedBox(
        width: 580,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight:
                (MediaQuery.sizeOf(context).height -
                        MediaQuery.viewInsetsOf(context).bottom -
                        270)
                    .clamp(24.0, MediaQuery.sizeOf(context).height * .62),
          ),
          child: _loading && _receipt == null
              ? const SizedBox(
                  height: 120,
                  child: Center(child: CircularProgressIndicator()),
                )
              : _error != null && _receipt == null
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
                              for (final modifier in line.modifiers)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: 3,
                                    left: 10,
                                  ),
                                  child: Text(
                                    '+ ${modifier.name} × ${line.effectiveModifierQuantity(modifier)} · ${money(modifier.unitCents)} each',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF26C778),
                                    ),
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
                      if (_receipt!.order.payment == 'cash' &&
                          _receipt!.order.cashReceivedCents != null) ...[
                        const Divider(),
                        _amount(
                          'Cash received',
                          _receipt!.order.cashReceivedCents!,
                        ),
                        _amount(
                          'Change to return',
                          _receipt!.order.changeCents!,
                        ),
                      ],
                      OrderChangeHistory(
                        edits: [..._unpaidEdits, ..._paidCorrections],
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
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton.icon(
                onPressed:
                    (_loading && _receipt == null) ||
                        _printing ||
                        _receipt?.canReprint != true
                    ? null
                    : _reprint,
                icon: const Icon(Icons.print_outlined),
                label: Text(_printing ? 'Sending…' : 'Reprint Receipt'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
              TextButton.icon(
                onPressed:
                    (_loading && _receipt == null) ||
                        _printing ||
                        _correcting ||
                        _receipt?.canReprint != true ||
                        _receipt!.lines.any((line) => line.itemId == null)
                    ? null
                    : _correct,
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Correct order'),
              ),
              TextButton.icon(
                onPressed: _loading || _printing || _correcting || _voiding
                    ? null
                    : _voidOrder,
                icon: const Icon(
                  Icons.block_outlined,
                  color: Colors.orangeAccent,
                ),
                label: Text(_voiding ? 'Voiding…' : 'Void bill'),
              ),
              TextButton.icon(
                onPressed: _printing
                    ? null
                    : () => showPrinterSetupDialog(context, _printer),
                icon: const Icon(Icons.bluetooth),
                label: const Text('Printer'),
              ),
              TextButton.icon(
                onPressed:
                    (_loading && _receipt == null) ||
                        _printing ||
                        _receipt?.canReprint != true
                    ? null
                    : _reprintKot,
                icon: const Icon(Icons.soup_kitchen_outlined),
                label: const Text('Print KOT'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _VoidRequest {
  const _VoidRequest(this.reason, this.restockTrackedStock);
  final String reason;
  final bool restockTrackedStock;
}
