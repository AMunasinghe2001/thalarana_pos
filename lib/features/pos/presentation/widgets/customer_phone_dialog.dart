import 'package:flutter/material.dart';
import '../../../../core/widgets/pos_dialog.dart';

Future<String?> showCustomerPhoneDialog(BuildContext context) =>
    showPosDialog<String>(
      context: context,
      builder: (_) => const _CustomerPhoneDialog(),
    );

class _CustomerPhoneDialog extends StatefulWidget {
  const _CustomerPhoneDialog();
  @override
  State<_CustomerPhoneDialog> createState() => _CustomerPhoneDialogState();
}

class _CustomerPhoneDialogState extends State<_CustomerPhoneDialog> {
  final _phone = TextEditingController();
  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: PosDialogHeader(
      icon: Icons.person_add_alt_1_outlined,
      title: 'Customer phone',
      subtitle: 'Optional · links this sale to customer history',
      onClose: () => Navigator.pop(context),
    ),
    content: TextField(
      controller: _phone,
      autofocus: true,
      keyboardType: TextInputType.phone,
      decoration: const InputDecoration(
        labelText: 'Phone number',
        hintText: 'e.g. 0771234567',
        helperText:
            'Existing phone numbers automatically use the same customer history.',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Skip'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _phone.text.trim()),
        child: const Text('Save customer'),
      ),
    ],
  );
}
