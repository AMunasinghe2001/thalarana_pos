import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/pos_dialog.dart';
import '../../../accounts/data/business_report.dart';
import '../../../orders/data/order_history_repository.dart';
import '../../../orders/data/customer_invoice_repository.dart';
import '../../../printer/data/printer_service.dart';
import 'invoice_payment_dialog.dart';

Future<void> showCustomerInvoicesDialog(
  BuildContext context, {
  VoidCallback? onChanged,
}) => showPosDialog<void>(
  context: context,
  builder: (_) => _CustomerInvoicesDialog(onChanged: onChanged),
);

class _CustomerInvoicesDialog extends StatefulWidget {
  const _CustomerInvoicesDialog({this.onChanged});
  final VoidCallback? onChanged;

  @override
  State<_CustomerInvoicesDialog> createState() =>
      _CustomerInvoicesDialogState();
}

class _CustomerInvoicesDialogState extends State<_CustomerInvoicesDialog> {
  final _printer = PrinterService();
  late final _repository = CustomerInvoiceRepository(Supabase.instance.client);
  late Future<List<Map<String, dynamic>>> _invoices;
  String? _busyInvoice;
  String? _busyAction;
  String? _error;

  @override
  void initState() {
    super.initState();
    _invoices = _repository.unpaidInvoices();
  }

  void _reload() {
    setState(() {
      _error = null;
      _invoices = _repository.unpaidInvoices();
    });
  }

  String _money(num value) => 'Rs. ${value.toStringAsFixed(2)}';

  List<ReceiptLine> _lines(Map<String, dynamic> invoice) =>
      (invoice['line_items'] as List).map((raw) {
        final line = Map<String, dynamic>.from(raw as Map);
        final modifiers = (line['modifiers'] as List? ?? const []).map((raw) {
          final modifier = Map<String, dynamic>.from(raw as Map);
          return ReceiptModifier(
            id: modifier['id'] as String?,
            name: modifier['name'] as String? ?? 'Extra',
            quantity: (modifier['quantity'] as num).toInt(),
            unitCents: (modifier['unit_cents'] as num).toInt(),
          );
        }).toList();
        return ReceiptLine(
          line['name'] as String,
          (line['quantity'] as num).toInt(),
          (line['unit_price'] as num).toDouble(),
          storedSubtotal: (line['subtotal'] as num).toDouble(),
          modifiers: modifiers,
        );
      }).toList();

  Future<void> _print(Map<String, dynamic> invoice) async {
    final number = invoice['invoice_number'] as String;
    if (_busyInvoice != null) return;
    setState(() {
      _busyInvoice = number;
      _busyAction = 'invoice';
      _error = null;
    });
    try {
      final issuedAt = DateTime.parse(invoice['issued_at'] as String).toUtc();
      final paid = invoice['status'] == 'paid';
      await _printer.printInvoice(
        orderNumber: (invoice['order_number'] as num).toInt(),
        dateTime: issuedAt,
        lines: _lines(invoice),
        total: (invoice['total_amount'] as num).toDouble(),
        subtotal: (invoice['subtotal_amount'] as num).toDouble(),
        discount: (invoice['discount_amount'] as num).toDouble(),
        orderType: invoice['order_type'] as String,
        paymentMethod: paid ? invoice['payment_method'] as String : 'pending',
        invoiceNumber: number,
        customerName: invoice['customer_name'] as String,
        customerContact: invoice['customer_contact'] as String? ?? '',
        dueDate: invoice['due_date'] as String,
        invoiceNote: invoice['invoice_note'] as String? ?? '',
        paymentStatus: paid ? 'PAID' : 'UNPAID',
      );
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not print invoice: $error');
    } finally {
      if (mounted) {
        setState(() {
          _busyInvoice = null;
          _busyAction = null;
        });
      }
    }
  }

  Future<void> _printKot(Map<String, dynamic> invoice) async {
    final number = invoice['invoice_number'] as String;
    if (_busyInvoice != null) return;
    setState(() {
      _busyInvoice = number;
      _busyAction = 'kot';
      _error = null;
    });
    try {
      await _printer.printKot(
        orderNumber: (invoice['order_number'] as num).toInt(),
        orderLabel: 'KOT - $number',
        dateTime: DateTime.parse(invoice['issued_at'] as String).toUtc(),
        lines: _lines(invoice),
        orderType: invoice['order_type'] as String,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Kitchen order ticket sent to printer.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not print KOT: $error');
    } finally {
      if (mounted) {
        setState(() {
          _busyInvoice = null;
          _busyAction = null;
        });
      }
    }
  }

  Future<void> _settle(
    Map<String, dynamic> invoice, {
    required bool printInvoice,
  }) async {
    if (_busyInvoice != null) return;
    final number = invoice['invoice_number'] as String;
    final totalCents = ((invoice['total_amount'] as num).toDouble() * 100)
        .round();
    final options = await showInvoicePaymentDialog(
      context,
      totalCents: totalCents,
      invoiceNumber: number,
      printInvoice: printInvoice,
    );
    if (options == null || !mounted) return;
    setState(() {
      _busyInvoice = number;
      _busyAction = 'payment';
      _error = null;
    });
    var settled = false;
    try {
      await _repository.settle(
        invoiceNumber: number,
        paymentMethod: options.paymentMethod,
        cashReceivedCents: options.cashReceivedCents,
      );
      settled = true;
      widget.onChanged?.call();
      _reload();
      if (options.printInvoice) {
        try {
          final lines = _lines(invoice);
          if (options.printInvoice) {
            await _printer.printInvoice(
              orderNumber: (invoice['order_number'] as num).toInt(),
              dateTime: DateTime.parse(invoice['issued_at'] as String).toUtc(),
              lines: lines,
              total: (invoice['total_amount'] as num).toDouble(),
              subtotal: (invoice['subtotal_amount'] as num).toDouble(),
              discount: (invoice['discount_amount'] as num).toDouble(),
              orderType: invoice['order_type'] as String,
              paymentMethod: options.paymentMethod,
              invoiceNumber: number,
              customerName: invoice['customer_name'] as String,
              customerContact: invoice['customer_contact'] as String? ?? '',
              dueDate: invoice['due_date'] as String,
              invoiceNote: invoice['invoice_note'] as String? ?? '',
              paymentStatus: 'PAID',
              cashReceived: options.cashReceivedCents == null
                  ? null
                  : options.cashReceivedCents! / 100,
            );
          }
        } catch (error) {
          if (mounted) {
            setState(
              () => _error = 'Payment saved, but printing failed: $error',
            );
          }
        }
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = settled
              ? 'Payment saved, but another step failed: $error'
              : 'Payment was not recorded: $error',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busyInvoice = null;
          _busyAction = null;
        });
      }
    }
  }

  void _showDetails(Map<String, dynamic> invoice) {
    final lines = _lines(invoice);
    showPosDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: PosDialogHeader(
          icon: Icons.receipt_long_outlined,
          title: invoice['invoice_number'] as String,
          subtitle:
              '${invoice['customer_name']} · ${(invoice['status'] as String).toUpperCase()}',
          onClose: () => Navigator.pop(context),
        ),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(invoice['customer_name'] as String),
              if ((invoice['customer_contact'] as String? ?? '').isNotEmpty)
                Text('Contact: ${invoice['customer_contact']}'),
              Text(
                'Issued: ${BusinessDate.iso(DateTime.parse(invoice['issued_at'] as String).toLocal())}',
              ),
              Text('Due: ${invoice['due_date']}'),
              if ((invoice['invoice_note'] as String? ?? '').isNotEmpty)
                Text('Note: ${invoice['invoice_note']}'),
              const Divider(height: 24),
              for (final line in lines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(child: Text('${line.name} × ${line.quantity}')),
                      Text(_money(line.subtotal)),
                    ],
                  ),
                ),
              const Divider(height: 24),
              _invoiceTotalRow('Subtotal', invoice['subtotal_amount'] as num),
              _invoiceTotalRow('Discount', invoice['discount_amount'] as num),
              _invoiceTotalRow(
                'Grand total',
                invoice['total_amount'] as num,
                strong: true,
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              _printKot(invoice);
            },
            icon: const Icon(Icons.soup_kitchen_outlined),
            label: const Text('KOT'),
            style: _invoiceActionStyle,
          ),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              _print(invoice);
            },
            icon: const Icon(Icons.receipt_long_outlined),
            label: const Text('Print invoice'),
            style: _invoiceActionStyle,
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _invoiceTotalRow(String label, num amount, {bool strong = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontWeight: strong ? FontWeight.w800 : null),
              ),
            ),
            Text(
              _money(amount),
              style: TextStyle(
                color: strong ? AppTheme.posGreen : null,
                fontWeight: strong ? FontWeight.w800 : null,
                fontSize: strong ? 17 : null,
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: PosDialogHeader(
      icon: Icons.request_quote_outlined,
      title: 'Invoices',
      subtitle: 'Customer credit invoices awaiting payment',
      onClose: () => Navigator.pop(context),
    ),
    content: SizedBox(
      width: 760,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .64,
        ),
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _invoices,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Could not load invoices.'),
                    TextButton(onPressed: _reload, child: const Text('Retry')),
                  ],
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final invoices = snapshot.data!;
            if (invoices.isEmpty) {
              return const Center(
                child: Text('No customer invoices are awaiting payment.'),
              );
            }
            return ListView.separated(
              shrinkWrap: true,
              itemCount: invoices.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final invoice = invoices[index];
                final number = invoice['invoice_number'] as String;
                final due = DateTime.parse(invoice['due_date'] as String);
                final overdue = due.isBefore(BusinessDate.today());
                return PosDialogTile(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InkWell(
                          onTap: () => _showDetails(invoice),
                          child: Row(
                            children: [
                              const Icon(Icons.receipt_long_outlined),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '$number · ${invoice['customer_name']}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      'Due ${invoice['due_date']}${overdue ? ' · OVERDUE' : ''}${(invoice['customer_contact'] as String? ?? '').isEmpty ? '' : ' · ${invoice['customer_contact']}'}',
                                    ),
                                  ],
                                ),
                              ),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerRight,
                                  child: Text(
                                    _money(invoice['total_amount'] as num),
                                    style: TextStyle(
                                      color: AppTheme.posGreen,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            SizedBox(
                              width: 146,
                              height: 38,
                              child: OutlinedButton.icon(
                                onPressed: _busyInvoice == null
                                    ? () => _printKot(invoice)
                                    : null,
                                icon: const Icon(Icons.soup_kitchen_outlined),
                                label: Text(
                                  _busyInvoice == number && _busyAction == 'kot'
                                      ? 'Printing…'
                                      : 'KOT',
                                ),
                                style: _invoiceActionStyle,
                              ),
                            ),
                            SizedBox(
                              width: 146,
                              height: 38,
                              child: OutlinedButton.icon(
                                onPressed: _busyInvoice == null
                                    ? () => _print(invoice)
                                    : null,
                                icon: const Icon(Icons.receipt_long_outlined),
                                label: Text(
                                  _busyInvoice == number
                                      ? 'Printing…'
                                      : 'Print invoice',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                style: _invoiceActionStyle,
                              ),
                            ),
                            PopupMenuButton<bool>(
                              enabled: _busyInvoice == null,
                              tooltip: 'Record payment options',
                              color: Theme.of(context).colorScheme.surface,
                              elevation: 6,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              popUpAnimationStyle: const AnimationStyle(
                                duration: Duration(milliseconds: 180),
                                curve: Curves.easeOutCubic,
                              ),
                              onSelected: (printInvoice) =>
                                  _settle(invoice, printInvoice: printInvoice),
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: false,
                                  child: Row(
                                    children: [
                                      Icon(Icons.payments_outlined, size: 18),
                                      SizedBox(width: 10),
                                      Text('Record payment only'),
                                    ],
                                  ),
                                ),
                                PopupMenuItem(
                                  value: true,
                                  child: Row(
                                    children: [
                                      Icon(Icons.print_outlined, size: 18),
                                      SizedBox(width: 10),
                                      Text('Pay & print invoice'),
                                    ],
                                  ),
                                ),
                              ],
                              child: Container(
                                width: 146,
                                height: 38,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.primary,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.payments_outlined,
                                        size: 16,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(width: 5),
                                      const Text(
                                        'Record payment',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 13,
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      const Icon(
                                        Icons.arrow_drop_down,
                                        size: 18,
                                        color: Colors.white,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    ),
    actions: [
      if (_error != null)
        Padding(padding: const EdgeInsets.only(left: 12), child: Text(_error!)),
      TextButton(
        onPressed: _busyInvoice == null ? _reload : null,
        child: const Text('Refresh'),
      ),
      TextButton(
        onPressed: _busyInvoice == null ? () => Navigator.pop(context) : null,
        child: const Text('Close'),
      ),
    ],
  );
}

const ButtonStyle _invoiceActionStyle = ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size(0, 38)),
  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 7)),
  shape: WidgetStatePropertyAll(
    RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
  ),
);
