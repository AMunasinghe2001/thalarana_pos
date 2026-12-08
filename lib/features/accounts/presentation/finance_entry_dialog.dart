import 'package:flutter/material.dart';
import '../../../core/widgets/cents_input_formatter.dart';
import '../../../core/widgets/pos_date_picker.dart';
import '../../../core/widgets/pos_select_field.dart';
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
  final _amount = TextEditingController(text: '0.00');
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
  Widget build(BuildContext context) {
    final compact = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Theme(
      data: Theme.of(context),
      child: AlertDialog(
        scrollable: true,
        titlePadding: EdgeInsets.fromLTRB(24, compact ? 16 : 24, 24, 0),
        contentPadding: EdgeInsets.fromLTRB(
          24,
          compact ? 12 : 20,
          24,
          compact ? 6 : 12,
        ),
        actionsPadding: EdgeInsets.fromLTRB(
          24,
          compact ? 4 : 8,
          24,
          compact ? 16 : 24,
        ),
        title: PosDialogHeader(
          icon: widget.type == 'income'
              ? Icons.add_circle_outline
              : Icons.account_balance_wallet_outlined,
          title: widget.type == 'income' ? 'Add other income' : 'Add expense',
          subtitle: 'Record a dated finance entry',
          onClose: () => Navigator.pop(context),
        ),
        content: SizedBox(
          width: compact ? 380 : 430,
          child: SingleChildScrollView(
            padding: EdgeInsets.only(top: compact ? 2 : 10),
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!compact) ...[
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
                  ],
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
                              setState(
                                () => _date = BusinessDate.date(selected),
                              );
                            }
                          },
                    icon: const Icon(Icons.calendar_month),
                    label: Text(BusinessDate.iso(_date)),
                  ),
                  SizedBox(height: compact ? 10 : 16),
                  TextFormField(
                    controller: _amount,
                    enabled: !_saving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: const [CentsInputFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'Amount (Rs.)',
                    ),
                    validator: (v) {
                      final cents = parseMoneyCents(v ?? '');
                      return cents == null || cents <= 0
                          ? 'Enter a positive amount with up to 2 decimals'
                          : null;
                    },
                  ),
                  SizedBox(height: compact ? 10 : 16),
                  PosSelectField<String>(
                    label: 'Category',
                    hint: 'Select a category',
                    value: _categoryId,
                    options: [
                      for (final category in widget.categories)
                        PosSelectOption(
                          category.id,
                          category.name,
                          Icons.category_outlined,
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _categoryId = value),
                    validator: (value) =>
                        value == null ? 'Select a category' : null,
                  ),
                  if (widget.type == 'expense') ...[
                    SizedBox(height: compact ? 8 : 14),
                    PosSelectField<String>(
                      label: 'Paid using',
                      value: _paymentMethod,
                      options: const [
                        PosSelectOption(
                          'cash',
                          'Cash',
                          Icons.payments_outlined,
                        ),
                        PosSelectOption(
                          'cash_drawer',
                          'Cash - Cash drawer',
                          Icons.point_of_sale_outlined,
                        ),
                        PosSelectOption(
                          'card',
                          'Card',
                          Icons.credit_card_outlined,
                        ),
                        PosSelectOption(
                          'bank_transfer',
                          'Bank transfer',
                          Icons.account_balance_outlined,
                        ),
                        PosSelectOption(
                          'other',
                          'Other',
                          Icons.more_horiz_rounded,
                        ),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _paymentMethod = value),
                    ),
                  ],
                  SizedBox(height: compact ? 6 : 8),
                  TextFormField(
                    controller: _note,
                    enabled: !_saving,
                    maxLength: 300,
                    maxLines: compact ? 1 : 2,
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
            style: TextButton.styleFrom(
              minimumSize: Size(88, compact ? 44 : 48),
            ),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(
              minimumSize: Size(126, compact ? 44 : 48),
            ),
            child: Text(_saving ? 'Saving…' : 'Save entry'),
          ),
        ],
      ),
    );
  }
}
