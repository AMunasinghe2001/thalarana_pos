import 'package:flutter/material.dart';
import '../../../../core/widgets/pos_dialog.dart';

import '../../data/repositories/order_repository.dart';

Future<List<SplitPayment>?> showSplitPaymentDialog(
  BuildContext context,
  int totalCents,
) => showPosDialog<List<SplitPayment>>(
  context: context,
  builder: (_) => _SplitPaymentDialog(totalCents),
);

class _SplitPaymentDialog extends StatefulWidget {
  const _SplitPaymentDialog(this.totalCents);
  final int totalCents;
  @override
  State<_SplitPaymentDialog> createState() => _SplitPaymentDialogState();
}

class _SplitPaymentDialogState extends State<_SplitPaymentDialog> {
  final _cash = TextEditingController();
  final _card = TextEditingController();
  final _transfer = TextEditingController();
  final _qr = TextEditingController();
  final _cashReceived = TextEditingController();
  int _cents(TextEditingController controller) {
    final value = double.tryParse(controller.text.trim()) ?? 0;
    return value < 0 ? 0 : (value * 100).round();
  }

  int get _paid =>
      _cents(_cash) + _cents(_card) + _cents(_transfer) + _cents(_qr);
  @override
  void dispose() {
    _cash.dispose();
    _card.dispose();
    _transfer.dispose();
    _qr.dispose();
    _cashReceived.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cash = _cents(_cash);
    final cashReceived = _cents(_cashReceived);
    final remaining = widget.totalCents - _paid;
    final valid = remaining == 0 && (cash == 0 || cashReceived >= cash);
    return Theme(
      data: Theme.of(context),
      child: AlertDialog(
        scrollable: true,
        title: PosDialogHeader(
          icon: Icons.call_split_rounded,
          title: 'Split payment',
          subtitle: 'Allocate the bill across payment methods',
          onClose: () => Navigator.pop(context),
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Bill total · Rs. ${(widget.totalCents / 100).toStringAsFixed(2)}',
              ),
              const SizedBox(height: 12),
              _amount('Cash', Icons.payments_outlined, _cash),
              if (cash > 0)
                _amount('Customer gave (cash)', Icons.money, _cashReceived),
              _amount('Card', Icons.credit_card_rounded, _card),
              _amount(
                'Bank transfer',
                Icons.account_balance_outlined,
                _transfer,
              ),
              _amount('LankaQR', Icons.qr_code_rounded, _qr),
              const SizedBox(height: 10),
              _row('Paid', _paid),
              _row('Balance remaining', remaining),
              if (cash > 0)
                _row(
                  'Cash change',
                  cashReceived >= cash ? cashReceived - cash : 0,
                ),
              if (!valid)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    remaining == 0
                        ? 'Cash received must cover the cash portion.'
                        : 'Enter payment amounts that total the bill.',
                    style: const TextStyle(color: Colors.orangeAccent),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: !valid
                ? null
                : () {
                    final payments = <SplitPayment>[];
                    void add(String method, int amount, [int? received]) {
                      if (amount > 0) {
                        payments.add(
                          SplitPayment(
                            method,
                            amount,
                            cashReceivedCents: received,
                          ),
                        );
                      }
                    }

                    add('cash', cash, cashReceived);
                    add('card', _cents(_card));
                    add('transfer', _cents(_transfer));
                    add('lanka_qr', _cents(_qr));
                    Navigator.pop(context, payments);
                  },
            child: const Text('Confirm payment'),
          ),
        ],
      ),
    );
  }

  Widget _amount(
    String label,
    IconData icon,
    TextEditingController controller,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: TextField(
      controller: controller,
      onChanged: (_) => setState(() {}),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: '$label (Rs.)',
        prefixIcon: Icon(icon),
      ),
    ),
  );
  Widget _row(String label, int cents) => Padding(
    padding: const EdgeInsets.only(top: 5),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Flexible(
          child: Text(
            'Rs. ${(cents / 100).toStringAsFixed(2)}',
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    ),
  );
}
