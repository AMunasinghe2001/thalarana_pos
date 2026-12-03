import 'package:flutter/material.dart';
import '../../../core/widgets/pos_date_picker.dart';
import 'package:uuid/uuid.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../data/accounts_repository.dart';
import '../data/business_report.dart';

class FinanceEntryDialog extends StatefulWidget {
  const FinanceEntryDialog({
    super.key,
    required this.repository,
    required this.type,
    required this.categories,
    required this.onSaved,
  });
  final AccountsRepository repository;
  final String type;
  final List<FinanceCategory> categories;
  final VoidCallback onSaved;
  @override
  State<FinanceEntryDialog> createState() => _FinanceEntryDialogState();
}

class _FinanceEntryDialogState extends State<FinanceEntryDialog> {
  final _requestId = const Uuid().v4();
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String? _categoryId;
  String _paymentMethod = 'cash';
  DateTime _date = BusinessDate.today();
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final categoryName = widget.categories
          .firstWhere((category) => category.id == _categoryId)
          .name;
      if (widget.type == 'expense') {
        await widget.repository.addWithPaymentMethod(
          requestId: _requestId,
          date: _date,
          type: widget.type,
          cents: parseMoneyCents(_amount.text)!,
          category: categoryName,
          note: _note.text,
          paymentMethod: _paymentMethod,
        );
      } else {
        await widget.repository.add(
          requestId: _requestId,
          date: _date,
          type: widget.type,
          cents: parseMoneyCents(_amount.text)!,
          category: categoryName,
          note: _note.text,
        );
      }
      widget.onSaved();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = accountsError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context),
    child: AlertDialog(
      scrollable: true,
      title: PosDialogHeader(
        icon: widget.type == 'income'
            ? Icons.add_circle_outline
            : Icons.account_balance_wallet_outlined,
        title: widget.type == 'income' ? 'Add other income' : 'Add expense',
        subtitle: 'Record a dated finance entry',
        onClose: () => Navigator.pop(context),
      ),
      content: SizedBox(
        width: 430,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 10),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.type == 'income'
                      ? 'POS sales are included automatically. Enter only income outside those sales.'
                      : 'Record actual spending, such as stock purchases, rent, salaries, gas or electricity.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF99A69B),
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _saving
                      ? null
                      : () async {
                          final selected = await showPosDatePicker(
                            context: context,
                            initialDate: _date,
                            firstDate: DateTime(2000),
                            lastDate: BusinessDate.today(),
                          );
                          if (mounted && selected != null) {
                            setState(() => _date = BusinessDate.date(selected));
                          }
                        },
                  icon: const Icon(Icons.calendar_month),
                  label: Text(BusinessDate.iso(_date)),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _amount,
                  enabled: !_saving,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Amount (Rs.)'),
                  validator: (v) {
                    final cents = parseMoneyCents(v ?? '');
                    return cents == null || cents <= 0
                        ? 'Enter a positive amount with up to 2 decimals'
                        : null;
                  },
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _categoryId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Category'),
                  hint: const Text('Select a category'),
                  items: [
                    for (final category in widget.categories)
                      DropdownMenuItem(
                        value: category.id,
                        child: Text(
                          category.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _categoryId = value),
                  validator: (value) =>
                      value == null ? 'Select a category' : null,
                ),
                if (widget.type == 'expense') ...[
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: _paymentMethod,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Paid using',
                      prefixIcon: Icon(Icons.payments_outlined),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('Cash')),
                      DropdownMenuItem(value: 'card', child: Text('Card')),
                      DropdownMenuItem(
                        value: 'bank_transfer',
                        child: Text('Bank transfer'),
                      ),
                      DropdownMenuItem(value: 'other', child: Text('Other')),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() => _paymentMethod = value);
                            }
                          },
                  ),
                ],
                const SizedBox(height: 8),
                TextFormField(
                  controller: _note,
                  enabled: !_saving,
                  maxLength: 300,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save entry'),
        ),
      ],
    ),
  );
}
