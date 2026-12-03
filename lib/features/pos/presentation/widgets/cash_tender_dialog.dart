import 'package:flutter/material.dart';
import '../../../../core/widgets/pos_dialog.dart';

/// Returns cents only after the cashier confirms a valid cash tender.
Future<int?> showCashTenderDialog(
  BuildContext context,
  int totalCents, {
  int? initialCents,
}) => showPosDialog<int>(
  context: context,
  barrierDismissible: true,
  builder: (_) =>
      _CashTenderDialog(totalCents: totalCents, initialCents: initialCents),
);

class _CashTenderDialog extends StatefulWidget {
  const _CashTenderDialog({required this.totalCents, this.initialCents});
  final int totalCents;
  final int? initialCents;

  @override
  State<_CashTenderDialog> createState() => _CashTenderDialogState();
}

class _CashTenderDialogState extends State<_CashTenderDialog> {
  int? _received;

  @override
  void initState() {
    super.initState();
    _received = widget.initialCents;
  }

  void _onChanged(String value) {
    final input = value.trim();
    final match = RegExp(r'^\d+(?:\.\d{1,2})?$').firstMatch(input);
    final parts = input.split('.');
    final whole = match == null ? null : int.tryParse(parts.first);
    final fraction = parts.length == 2
        ? int.tryParse(parts.last.padRight(2, '0'))
        : 0;
    final cents = whole == null || fraction == null
        ? null
        : whole * 100 + fraction;
    setState(() => _received = cents);
  }

  @override
  Widget build(BuildContext context) {
    final valid = _received != null && _received! >= widget.totalCents;
    String money(int cents) => 'Rs. ${(cents / 100).toStringAsFixed(2)}';
    return Theme(
      data: Theme.of(context),
      child: AlertDialog(
        scrollable: true,
        title: PosDialogHeader(
          icon: Icons.payments_outlined,
          title: 'Cash received',
          subtitle: 'Count the cash before completing this bill',
          onClose: () => Navigator.pop(context),
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Enter the amount the customer gave you before saving the bill.',
              ),
              const SizedBox(height: 20),
              TextFormField(
                initialValue: widget.initialCents == null
                    ? ''
                    : (widget.initialCents! / 100).toStringAsFixed(2),
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Customer gave (Rs.)',
                  prefixIcon: Icon(Icons.payments_outlined),
                ),
                onChanged: _onChanged,
                onFieldSubmitted: (_) {
                  if (valid) Navigator.pop(context, _received);
                },
              ),
              const SizedBox(height: 18),
              _row('Bill total', money(widget.totalCents)),
              const SizedBox(height: 8),
              _row(
                'Change to return',
                valid ? money(_received! - widget.totalCents) : '-',
              ),
              if (_received != null && !valid) ...[
                const SizedBox(height: 10),
                const Text(
                  'Cash received must cover the bill total.',
                  style: TextStyle(color: Colors.orangeAccent),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: valid ? () => Navigator.pop(context, _received) : null,
            child: const Text('Continue'),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) => Row(
    children: [
      Expanded(child: Text(label)),
      Flexible(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    ],
  );
}
