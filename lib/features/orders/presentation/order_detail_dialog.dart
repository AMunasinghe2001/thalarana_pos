import 'package:flutter/material.dart';
import '../../../core/data/app_data_sync.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/admin_passcode_dialog.dart';
import '../../../core/widgets/app_notice.dart';
import '../../../core/widgets/payment_status_badge.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../../../core/presentation/business_time.dart';
import '../../accounts/data/business_report.dart';
import '../../printer/data/printer_service.dart';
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
      final receipt = _receipt!;
      if (receipt.order.isCustomerInvoice) {
        final order = receipt.order;
        final lines = receipt.lines
            .map(
              (line) => ReceiptLine(
                line.name,
                line.quantity,
                line.unitCents / 100,
                storedSubtotal: line.subtotalCents / 100,
                modifiers: line.modifiers,
              ),
            )
            .toList();
        await _printer.printInvoice(
          orderNumber: order.number,
          dateTime: order.createdAt,
          lines: lines,
          total: order.totalCents / 100,
          subtotal: receipt.subtotalCents / 100,
          discount: order.discountCents / 100,
          orderType: order.type,
          paymentMethod: order.isUnpaid ? 'pending' : order.payment,
          invoiceNumber: order.invoiceNumber,
          customerName: order.customerName,
          customerContact: order.customerContact,
          dueDate: order.dueDate,
          invoiceNote: order.invoiceNote,
          paymentStatus: order.isUnpaid ? 'UNPAID' : 'PAID',
          cashReceived: order.cashReceivedCents == null
              ? null
              : order.cashReceivedCents! / 100,
        );
      } else {
        await _printer.printOrderReceipt(receipt, printKot: false);
      }
      if (mounted) {
        setState(
          () => _printMessage = receipt.order.isCustomerInvoice
              ? 'Invoice sent to printer. No sale or stock was changed.'
              : 'Receipt sent to printer. No sale or stock was changed.',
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

  Future<void> _printBill() async {
    final receipt = _receipt;
    if (_printing || receipt == null || !receipt.canReprint) return;
    setState(() {
      _printing = true;
      _printMessage = null;
    });
    try {
      final order = receipt.order;
      final lines = receipt.lines
          .map(
            (line) => ReceiptLine(
              line.name,
              line.quantity,
              line.unitCents / 100,
              storedSubtotal: line.subtotalCents / 100,
              modifiers: line.modifiers,
              modifiersPerItem: line.modifiersArePerItem,
            ),
          )
          .toList();
      await _printer.printReceipt(
        orderNumber: order.number,
        orderLabel: 'BILL #${order.number}',
        dateTime: order.createdAt,
        lines: lines,
        total: order.totalCents / 100,
        subtotal: receipt.subtotalCents / 100,
        discount: order.discountCents / 100,
        orderType: order.type,
        paymentMethod: order.payment,
        cashReceived: order.cashReceivedCents == null
            ? null
            : order.cashReceivedCents! / 100,
      );
      if (mounted) {
        setState(
          () => _printMessage =
              'Bill sent to printer. No sale or stock was changed.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _printMessage =
              'Could not print the bill. Check the printer connection and paper.',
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
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Checkbox(
                      value: restock,
                      onChanged: (value) =>
                          setDialogState(() => restock = value ?? false),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Return sealed tracked goods to stock'),
                            SizedBox(height: 4),
                            Text(
                              'Only select this for unopened drinks or cigarettes that can be sold again. Prepared food is never returned to stock.',
                              style: TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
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
    data: AppTheme.adminControls(Theme.of(context)),
    child: AlertDialog(
      scrollable: true,
      title: PosDialogHeader(
        icon: Icons.receipt_long_outlined,
        title: _receipt == null
            ? 'Order details'
            : _receipt!.order.isCustomerInvoice
            ? 'Invoice ${_receipt!.order.invoiceNumber}'
            : 'Receipt ${_receipt!.order.displayNumber}',
        subtitle: _receipt?.order.isCustomerInvoice == true
            ? 'Customer invoice, payment and print actions'
            : 'Items, payment and receipt actions',
        onClose: () => Navigator.pop(context),
      ),
      content: SizedBox(
        width: 680,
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
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppNotice(tone: AppNoticeTone.error, message: _error!),
                    TextButton(onPressed: _load, child: const Text('Retry')),
                  ],
                )
              : SingleChildScrollView(
                  // Keep the final notice clear of the scroll edge and action
                  // bar on tablet-height dialogs.
                  padding: const EdgeInsets.only(bottom: 16),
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
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(_receipt!.order.type.toUpperCase()),
                          PaymentStatusBadge(
                            paid: !_receipt!.order.isUnpaid,
                            paymentMethod: _receipt!.order.payment,
                            compact: true,
                          ),
                        ],
                      ),
                      if (_receipt!.order.isCustomerInvoice) ...[
                        if ((_receipt!.order.customerName ?? '').isNotEmpty)
                          Text('Customer: ${_receipt!.order.customerName}'),
                        if ((_receipt!.order.customerContact ?? '').isNotEmpty)
                          Text('Contact: ${_receipt!.order.customerContact}'),
                        if ((_receipt!.order.dueDate ?? '').isNotEmpty)
                          Text('Due: ${_receipt!.order.dueDate}'),
                        if ((_receipt!.order.invoiceNote ?? '').isNotEmpty)
                          Text('Note: ${_receipt!.order.invoiceNote}'),
                      ],
                      if (_receipt!.hasLegacyNames)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: AppNotice(
                            compact: true,
                            message:
                                'Legacy receipt: original prices are retained; item names use the current menu and line ordering may differ.',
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
                        const AppNotice(
                          message:
                              'Receipt lines are missing or do not match the stored total. Reprint is disabled; check order_items read permissions.',
                        ),
                      if (_printMessage != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12, bottom: 4),
                          child: AppNotice(
                            tone:
                                _printMessage!.startsWith('Bill was not voided')
                                ? AppNoticeTone.error
                                : _printMessage!.startsWith('Could not')
                                ? AppNoticeTone.warning
                                : AppNoticeTone.success,
                            message: _printMessage!,
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ),
      actions: [
        SizedBox(
          width: (MediaQuery.sizeOf(context).width - 96)
              .clamp(200.0, 720.0)
              .toDouble(),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_receipt?.order.isCustomerInvoice == true)
                  OutlinedButton.icon(
                    onPressed: _printing || _receipt?.canReprint != true
                        ? null
                        : _printBill,
                    icon: const Icon(Icons.receipt_outlined),
                    label: const Text('Print bill'),
                  ),
                if (_receipt?.order.isCustomerInvoice == true)
                  const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed:
                      (_loading && _receipt == null) ||
                          _printing ||
                          _receipt?.canReprint != true
                      ? null
                      : _reprint,
                  icon: const Icon(Icons.print_outlined),
                  label: Text(
                    _printing
                        ? 'Sending…'
                        : _receipt?.order.isCustomerInvoice == true
                        ? 'Print Invoice'
                        : 'Reprint Receipt',
                  ),
                ),
                const SizedBox(width: 8),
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
                const SizedBox(width: 8),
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
                const SizedBox(width: 8),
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
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ],
            ),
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
