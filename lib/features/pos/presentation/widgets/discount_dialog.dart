import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/pos_dialog.dart';

class DiscountSelection {
  const DiscountSelection({required this.cents, required this.reason});
  final int cents;
  final String reason;
}

class DiscountDialog extends StatefulWidget {
  const DiscountDialog({
    super.key,
    required this.subtotalCents,
    required this.discountCents,
  });
  final int subtotalCents, discountCents;
  @override
  State<DiscountDialog> createState() => _DiscountDialogState();
}

class _DiscountDialogState extends State<DiscountDialog> {
  late final _controller = TextEditingController(
    text: (widget.discountCents / 100).toStringAsFixed(2),
  );
  final _reasonController = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _percent = false;
  @override
  void dispose() {
    _controller.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context),
    child: AlertDialog(
      scrollable: true,
      title: PosDialogHeader(
        icon: Icons.percent_rounded,
        title: 'Bill discount',
        subtitle: 'Apply a fixed amount or percentage',
        onClose: () => Navigator.pop(context),
      ),
      content: SizedBox(
        width: 360,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: PosPalette.of(context).field,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Bill subtotal: Rs. ${(widget.subtotalCents / 100).toStringAsFixed(2)}',
                  style: TextStyle(
                    color: PosPalette.of(context).accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Percentage (%)'),
                value: _percent,
                onChanged: (value) => setState(() {
                  _percent = value;
                  _controller.text = '0';
                }),
              ),
              TextFormField(
                controller: _controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: _percent ? 'Discount (%)' : 'Discount (Rs.)',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                validator: (value) {
                  final number = double.tryParse(value ?? '');
                  if (number == null ||
                      !number.isFinite ||
                      number < 0 ||
                      !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(value!)) {
                    return 'Enter a valid value (up to 2 decimals)';
                  }
                  if (_percent
                      ? number > 100
                      : (number * 100).round() > widget.subtotalCents) {
                    return 'Discount exceeds the bill';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _reasonController,
                minLines: 1,
                maxLines: 2,
                maxLength: 160,
                decoration: InputDecoration(
                  labelText: 'Reason for discount',
                  hintText: 'Required when applying a discount',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                validator: (value) {
                  final amount = double.tryParse(_controller.text) ?? 0;
                  if (amount > 0 && (value?.trim().isEmpty ?? true)) {
                    return 'Enter a reason for this discount';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              Text(
                'Percentage is applied to the current subtotal and saved as a fixed bill discount.',
                style: TextStyle(
                  fontSize: 12,
                  color: PosPalette.of(context).muted,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(
            context,
            const DiscountSelection(cents: 0, reason: ''),
          ),
          child: const Text('Remove discount'),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            final value = double.parse(_controller.text);
            Navigator.pop(
              context,
              DiscountSelection(
                cents: _percent
                    ? (widget.subtotalCents * value / 100).round()
                    : (value * 100).round(),
                reason: _reasonController.text.trim(),
              ),
            );
          },
          child: const Text('Apply'),
        ),
      ],
    ),
  );
}
