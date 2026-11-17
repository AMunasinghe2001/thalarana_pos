import 'package:flutter/material.dart';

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
  final _form = GlobalKey<FormState>();
  bool _percent = false;
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Bill discount'),
    content: SizedBox(
      width: 360,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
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
                border: const OutlineInputBorder(),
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
            const Text(
              'Percentage is applied to the current subtotal and saved as a fixed bill discount.',
              style: TextStyle(fontSize: 12),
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
        onPressed: () => Navigator.pop(context, 0),
        child: const Text('Remove discount'),
      ),
      FilledButton(
        onPressed: () {
          if (!_form.currentState!.validate()) return;
          final value = double.parse(_controller.text);
          Navigator.pop(
            context,
            _percent
                ? (widget.subtotalCents * value / 100).round()
                : (value * 100).round(),
          );
        },
        child: const Text('Apply'),
      ),
    ],
  );
}
