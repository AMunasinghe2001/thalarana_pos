import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/widgets/pos_dialog.dart';

class InvoicePaymentOptions {
  const InvoicePaymentOptions({
    required this.paymentMethod,
    required this.cashReceivedCents,
    required this.printInvoice,
  });

  final String paymentMethod;
  final int? cashReceivedCents;
  final bool printInvoice;
}

Future<InvoicePaymentOptions?> showInvoicePaymentDialog(
  BuildContext context, {
  required int totalCents,
  required String invoiceNumber,
  required bool printInvoice,
}) => showPosDialog<InvoicePaymentOptions>(
  context: context,
  builder: (_) => _InvoicePaymentDialog(
    totalCents: totalCents,
    invoiceNumber: invoiceNumber,
    printInvoice: printInvoice,
  ),
);

class _InvoicePaymentDialog extends StatefulWidget {
  const _InvoicePaymentDialog({
    required this.totalCents,
    required this.invoiceNumber,
    required this.printInvoice,
  });

  final int totalCents;
  final String invoiceNumber;
  final bool printInvoice;

  @override
  State<_InvoicePaymentDialog> createState() => _InvoicePaymentDialogState();
}

class _InvoicePaymentDialogState extends State<_InvoicePaymentDialog> {
  final _formKey = GlobalKey<FormState>();
  final _cashFocus = FocusNode();
  late final TextEditingController _cash = TextEditingController(text: '0.00');
  String _method = 'cash';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _cashFocus.requestFocus();
      _cash.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _cash.text.length,
      );
    });
  }

  @override
  void dispose() {
    _cashFocus.dispose();
    _cash.dispose();
    super.dispose();
  }

  String? _validateCash(String? value) {
    if (_method != 'cash') return null;
    final amount = double.tryParse((value ?? '').trim());
    if (amount == null || !amount.isFinite || amount < 0) {
      return 'Enter the cash amount received.';
    }
    if ((amount * 100).round() < widget.totalCents) {
      return 'Cash received must cover the invoice total.';
    }
    return null;
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final cashCents = _method == 'cash'
        ? (double.parse(_cash.text.trim()) * 100).round()
        : null;
    Navigator.pop(
      context,
      InvoicePaymentOptions(
        paymentMethod: _method,
        cashReceivedCents: cashCents,
        printInvoice: widget.printInvoice,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: PosDialogHeader(
      icon: Icons.payments_outlined,
      title: 'Record invoice payment',
      subtitle:
          '${widget.invoiceNumber} - Rs. ${(widget.totalCents / 100).toStringAsFixed(2)}',
      onClose: () => Navigator.pop(context),
    ),
    content: SizedBox(
      width: 460,
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _method,
              isExpanded: true,
              dropdownColor: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(14),
              elevation: 6,
              menuMaxHeight: 240,
              decoration: const InputDecoration(
                labelText: 'Payment method',
                prefixIcon: Icon(Icons.account_balance_wallet_outlined),
              ),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(value: 'card', child: Text('Card')),
                DropdownMenuItem(
                  value: 'transfer',
                  child: Text('Bank transfer'),
                ),
              ],
              onChanged: (value) => setState(() => _method = value ?? 'cash'),
            ),
            if (_method == 'cash') ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _cash,
                focusNode: _cashFocus,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Cash received (Rs.)',
                  prefixIcon: Icon(Icons.payments_outlined),
                ),
                onChanged: (_) => setState(() {}),
                validator: _validateCash,
              ),
              const SizedBox(height: 14),
              _amountRow('Invoice total', widget.totalCents, emphasize: true),
              const SizedBox(height: 8),
              _amountRow('Change to return', _changeCents),
            ],
            const SizedBox(height: 12),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton.icon(
        onPressed: _submit,
        icon: Icon(
          widget.printInvoice
              ? Icons.receipt_long_outlined
              : Icons.save_outlined,
        ),
        label: Text(
          widget.printInvoice ? 'Pay & print invoice' : 'Record payment',
        ),
        style: _paymentActionStyle,
      ),
    ],
  );

  int _receivedCents() {
    final amount = double.tryParse(_cash.text.trim());
    if (amount == null || !amount.isFinite || amount < 0) return 0;
    return (amount * 100).round();
  }

  int get _changeCents =>
      (_receivedCents() - widget.totalCents).clamp(0, 1 << 31);

  Widget _amountRow(String label, int cents, {bool emphasize = false}) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(fontWeight: emphasize ? FontWeight.w700 : null),
        ),
      ),
      Text(
        'Rs. ${(cents / 100).toStringAsFixed(2)}',
        style: TextStyle(fontWeight: emphasize ? FontWeight.w700 : null),
      ),
    ],
  );
}

const ButtonStyle _paymentActionStyle = ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size(0, 42)),
  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
  shape: WidgetStatePropertyAll(
    RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
  ),
);
