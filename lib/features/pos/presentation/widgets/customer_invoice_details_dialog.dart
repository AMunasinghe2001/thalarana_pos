import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../accounts/data/business_report.dart';
import '../../../../core/widgets/pos_dialog.dart';

class CustomerInvoiceDetails {
  const CustomerInvoiceDetails({
    required this.customerName,
    required this.contact,
    required this.dueDate,
    required this.note,
    required this.printAfterSave,
    required this.printKot,
  });

  final String customerName;
  final String contact;
  final DateTime dueDate;
  final String note;
  final bool printAfterSave;
  final bool printKot;
}

Future<CustomerInvoiceDetails?> showCustomerInvoiceDetailsDialog(
  BuildContext context,
) => showPosDialog<CustomerInvoiceDetails>(
  context: context,
  builder: (_) => const _CustomerInvoiceDetailsDialog(),
);

class _CustomerInvoiceDetailsDialog extends StatefulWidget {
  const _CustomerInvoiceDetailsDialog();

  @override
  State<_CustomerInvoiceDetailsDialog> createState() =>
      _CustomerInvoiceDetailsDialogState();
}

class _CustomerInvoiceDetailsDialogState
    extends State<_CustomerInvoiceDetailsDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _contact = TextEditingController();
  final _note = TextEditingController();
  DateTime _dueDate = BusinessDate.today();
  bool _printKot = false;

  String? _validateContact(String? value) {
    final input = value?.trim() ?? '';
    if (input.isEmpty) return null;
    return RegExp(r'^0[0-9]{9}$').hasMatch(input)
        ? null
        : 'Enter a 10-digit phone number starting with 0.';
  }

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _chooseDueDate() async {
    final today = BusinessDate.today();
    final selected = await showDatePicker(
      context: context,
      initialDate: today,
      firstDate: today,
      lastDate: DateTime(today.year + 5),
      barrierColor: Colors.transparent,
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          datePickerTheme: Theme.of(
            context,
          ).datePickerTheme.copyWith(elevation: 2),
        ),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (selected != null && mounted) setState(() => _dueDate = selected);
  }

  void _submit({required bool printAfterSave}) {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      CustomerInvoiceDetails(
        customerName: _name.text.trim(),
        contact: _contact.text.trim(),
        dueDate: _dueDate,
        note: _note.text.trim(),
        printAfterSave: printAfterSave,
        printKot: _printKot,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: PosDialogHeader(
      icon: Icons.request_quote_outlined,
      title: 'Issue customer invoice',
      subtitle:
          'Save it as unpaid. Choose the payment method later in Invoices.',
      onClose: () => Navigator.pop(context),
    ),
    content: SizedBox(
      width: 460,
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _name,
              autofocus: true,
              maxLength: 160,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Customer / Company name',
                prefixIcon: Icon(Icons.business_outlined),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter a customer or company name.'
                  : null,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _contact,
              maxLength: 10,
              keyboardType: TextInputType.phone,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(10),
              ],
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Phone / Contact (optional)',
                prefixIcon: Icon(Icons.phone_outlined),
              ),
              validator: _validateContact,
            ),
            const SizedBox(height: 8),
            Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _chooseDueDate,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.event_outlined),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Due date',
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                            const SizedBox(height: 2),
                            Text(BusinessDate.iso(_dueDate)),
                          ],
                        ),
                      ),
                      const Icon(Icons.calendar_month_outlined),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _note,
              maxLength: 500,
              minLines: 2,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Invoice note (optional)',
                alignLabelWithHint: true,
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _printKot,
              onChanged: (value) => setState(() => _printKot = value ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Print kitchen order ticket (KOT)'),
              subtitle: const Text(
                'Optional. Save only prints the KOT without the invoice.',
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
      OutlinedButton.icon(
        onPressed: () => _submit(printAfterSave: false),
        icon: const Icon(Icons.save_outlined),
        label: const Text('Save only'),
      ),
      FilledButton.icon(
        onPressed: () => _submit(printAfterSave: true),
        icon: const Icon(Icons.receipt_long_outlined),
        label: const Text('Save & print'),
      ),
    ],
  );
}
