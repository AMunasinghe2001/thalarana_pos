import 'dart:async';
import '../../../core/data/app_data_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/presentation/business_time.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../../../core/widgets/pos_select_field.dart';
import '../../accounts/data/business_report.dart';
import '../../accounts/presentation/business_date_controls.dart';
import '../data/order_history_repository.dart';
import '../data/customer_invoice_repository.dart';
import '../../pos/data/repositories/unpaid_bill_repository.dart';
import '../../pos/presentation/widgets/cash_tender_dialog.dart';
import '../../printer/data/printer_service.dart';
import 'order_detail_dialog.dart';
import 'order_change_history.dart';
import 'order_history_cubit.dart';

/// Reachable from the PIN-authorized Admin area, never from Cash Drawer.
class OrderHistoryPage extends StatefulWidget {
  const OrderHistoryPage({
    super.key,
    this.repository,
    this.embedded = false,
    this.navigation,
  });
  final OrderHistoryRepository? repository;
  final bool embedded;
  final Widget? navigation;
  @override
  State<OrderHistoryPage> createState() => OrderHistoryPageState();
}

class _UnpaidHistoryDialog extends StatefulWidget {
  const _UnpaidHistoryDialog({
    required this.order,
    required this.repository,
    required this.onSettled,
  });
  final PastOrder order;
  final OrderHistoryRepository repository;
  final VoidCallback onSettled;

  @override
  State<_UnpaidHistoryDialog> createState() => _UnpaidHistoryDialogState();
}

class _UnpaidHistoryDialogState extends State<_UnpaidHistoryDialog> {
  late Future<({Map<String, dynamic>? bill, List<Map<String, dynamic>> edits})>
  _detailsFuture;
  PastOrder get order => widget.order;
  OrderHistoryRepository get repository => widget.repository;
  final _printer = PrinterService();
  Map<String, dynamic>? _bill;
  bool _busy = false;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    _detailsFuture = _load();
    _detailsFuture.then((details) {
      if (mounted) setState(() => _bill = details.bill);
    }, onError: (Object _) {});
  }

  void _reloadDetails() {
    final future = _load();
    setState(() {
      _bill = null;
      _detailsFuture = future;
    });
    future.then((details) {
      if (mounted) setState(() => _bill = details.bill);
    }, onError: (Object _) {});
  }

  Future<void> _printInvoice({bool asInvoice = true}) async {
    final bill = _bill;
    if (bill == null || _busy) return;
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      final items = bill['display_items'] as List;
      final lines = items.map((raw) {
        final line = Map<String, dynamic>.from(raw as Map);
        final modifiers = (line['modifiers'] as List? ?? const []).map((
          rawModifier,
        ) {
          final modifier = Map<String, dynamic>.from(rawModifier as Map);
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
      if (order.isCustomerInvoice && asInvoice) {
        await _printer.printInvoice(
          orderNumber: order.number,
          dateTime: order.createdAt,
          lines: lines,
          total: (bill['total_amount'] as num).toDouble(),
          subtotal:
              (bill['total_amount'] as num).toDouble() +
              (bill['discount_amount'] as num).toDouble(),
          discount: (bill['discount_amount'] as num).toDouble(),
          orderType: order.type,
          paymentMethod: 'pending',
          invoiceNumber: order.invoiceNumber,
          customerName: order.customerName,
          customerContact: order.customerContact,
          dueDate: order.dueDate,
          invoiceNote: order.invoiceNote,
          paymentStatus: 'UNPAID',
        );
      } else {
        await _printer.printReceipt(
          orderNumber: order.number,
          orderLabel: 'ORDER #${order.number} - UNPAID',
          dateTime: order.createdAt,
          lines: lines,
          total: (bill['total_amount'] as num).toDouble(),
          subtotal:
              (bill['total_amount'] as num).toDouble() +
              (bill['discount_amount'] as num).toDouble(),
          discount: (bill['discount_amount'] as num).toDouble(),
          orderType: order.type,
          paymentMethod: 'pending',
        );
      }
      if (mounted) {
        setState(
          () => _feedback = order.isCustomerInvoice && asInvoice
              ? 'Invoice sent to printer.'
              : 'Bill sent to printer.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _feedback = 'Could not print invoice: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _settle() async {
    final bill = _bill;
    if (bill == null || _busy) return;
    final payment = await showPosDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: PosDialogHeader(
          icon: Icons.payments_outlined,
          title: 'Payment method',
          subtitle: 'Record how this unpaid bill was settled',
          onClose: () => Navigator.pop(dialogContext),
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final method in ['cash', 'card', 'transfer'])
                PosDialogTile(
                  onTap: () => Navigator.pop(dialogContext, method),
                  child: ListTile(
                    leading: Icon(switch (method) {
                      'cash' => Icons.payments_outlined,
                      'card' => Icons.credit_card_outlined,
                      _ => Icons.account_balance_outlined,
                    }),
                    title: Text(method.toUpperCase()),
                    trailing: const Icon(Icons.chevron_right),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (payment == null || !mounted) return;
    final amountCents = ((bill['total_amount'] as num).toDouble() * 100)
        .round();
    final cashReceivedCents = payment == 'cash'
        ? await showCashTenderDialog(context, amountCents)
        : null;
    if (!mounted || (payment == 'cash' && cashReceivedCents == null)) return;
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      if (order.isCustomerInvoice) {
        await CustomerInvoiceRepository(repository.client).settle(
          invoiceNumber: order.invoiceNumber!,
          paymentMethod: payment,
          cashReceivedCents: cashReceivedCents,
        );
      } else {
        await UnpaidBillRepository(
          repository.client,
        ).settle(bill['id'] as String, payment, cashReceivedCents);
      }
      widget.onSettled();
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() => _feedback = 'Could not settle invoice: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<({Map<String, dynamic>? bill, List<Map<String, dynamic>> edits})>
  _load() async {
    final bill = await repository.unpaidBill(order.id);
    List<Map<String, dynamic>> edits = const [];
    try {
      edits = await repository.unpaidEdits(order.number);
    } catch (_) {
      // Older installations may not have the unpaid audit migration yet.
    }
    return (bill: bill, edits: edits);
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.adminControls(Theme.of(context)),
    child: AlertDialog(
      scrollable: true,
      title: PosDialogHeader(
        icon: order.isCustomerInvoice
            ? Icons.request_quote_outlined
            : Icons.receipt_long_outlined,
        title: '${order.invoiceNumber ?? 'Order #${order.number}'} · Unpaid',
        subtitle: 'Order details, payment and print actions',
        onClose: () => Navigator.pop(context),
      ),
      content: SizedBox(
        width: 580,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .62,
          ),
          child: FutureBuilder<({Map<String, dynamic>? bill, List<Map<String, dynamic>> edits})>(
            future: _detailsFuture,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Could not load order details: ${snapshot.error}'),
                      TextButton(
                        onPressed: _reloadDetails,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const SizedBox(
                  height: 120,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final bill = snapshot.data!.bill;
              if (bill == null) {
                return const Center(
                  child: Text(
                    'This order has been paid. Close and refresh Order History.',
                  ),
                );
              }
              final items = bill['display_items'] as List;
              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${sriLankaDateTime(order.createdAt)} · ${order.type.toUpperCase()}',
                    ),
                    if (order.isCustomerInvoice) ...[
                      Text('Customer: ${order.customerName}'),
                      if ((order.customerContact ?? '').isNotEmpty)
                        Text('Contact: ${order.customerContact}'),
                      if (order.dueDate != null) Text('Due: ${order.dueDate}'),
                      if ((order.invoiceNote ?? '').isNotEmpty)
                        Text('Note: ${order.invoiceNote}'),
                    ],
                    const Divider(height: 24),
                    for (final raw in items)
                      Builder(
                        builder: (_) {
                          final line = raw as Map<String, dynamic>;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              '${line['name']} × ${line['quantity']} · Rs. ${((line['subtotal'] as num).toDouble()).toStringAsFixed(2)}',
                            ),
                          );
                        },
                      ),
                    const Divider(height: 24),
                    Text(
                      'Discount: Rs. ${((bill['discount_amount'] as num).toDouble()).toStringAsFixed(2)}',
                    ),
                    Text(
                      'Total: Rs. ${((bill['total_amount'] as num).toDouble()).toStringAsFixed(2)}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    OrderChangeHistory(edits: snapshot.data!.edits),
                    if (_feedback != null) ...[
                      const SizedBox(height: 12),
                      Text(_feedback!),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
      actions: [
        SizedBox(
          width: (MediaQuery.sizeOf(context).width - 96)
              .clamp(200.0, 720.0)
              .toDouble(),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (order.isCustomerInvoice) ...[
                  OutlinedButton.icon(
                    onPressed: _busy || _bill == null
                        ? null
                        : () => _printInvoice(asInvoice: false),
                    icon: const Icon(Icons.receipt_outlined),
                    label: const Text('Print bill'),
                  ),
                  const SizedBox(width: 8),
                ],
                FilledButton.icon(
                  onPressed: _busy || _bill == null ? null : _printInvoice,
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: Text(
                    _busy
                        ? 'Printing…'
                        : order.isCustomerInvoice
                        ? 'Print invoice'
                        : 'Print receipt',
                  ),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: _busy || _bill == null ? null : _settle,
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('Mark as Paid'),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class OrderHistoryPageState extends State<OrderHistoryPage> {
  late final AppAutoRefresh _autoRefresh;
  late final _repository =
      widget.repository ?? OrderHistoryRepository(Supabase.instance.client);
  late final _cubit = OrderHistoryCubit(_repository);
  final _search = TextEditingController();
  Timer? _debounce;
  ReportRange _range = ReportRange.forPeriod(
    ReportPeriod.day,
    BusinessDate.today(),
  );
  String _type = 'all';
  bool _unpaidOnly = false;
  bool _paidOnly = false;
  bool _invoiceOnly = false;
  // Kept null: unpaid history now follows the selected period and has no
  // all-time aging summary panel.
  Future<UnpaidBillsSummary>? _unpaidSummaryFuture;
  ReportPeriod _period = ReportPeriod.day;
  @override
  void initState() {
    super.initState();
    _autoRefresh = AppAutoRefresh(
      areas: {AppDataArea.orders},
      refresh: refresh,
      canRefresh: () => mounted,
      canPoll: () => mounted && !_cubit.state.loading,
    );
    _apply();
  }

  @override
  void dispose() {
    _autoRefresh.dispose();
    _debounce?.cancel();
    _search.dispose();
    _cubit.close();
    super.dispose();
  }

  void _apply() {
    _debounce?.cancel();
    _cubit.load(
      HistoryFilter(
        range: _range,
        search: _search.text,
        type: _type == 'all' ? null : _type,
        unpaidOnly: _unpaidOnly,
        paidOnly: _paidOnly,
        invoiceOnly: _invoiceOnly,
        allUnpaidDates: false,
      ),
    );
  }

  void showUnpaidOnly() {
    if (!mounted) return;
    setState(() {
      _unpaidOnly = true;
      _paidOnly = false;
      _invoiceOnly = false;
      _type = 'all';
      _search.clear();
    });
    _apply();
  }

  /// Allows the shared admin app bar to refresh this section without a second
  /// Scaffold/app bar. Repeated refresh taps do not stack identical requests.
  void refresh() {
    if (mounted && !_cubit.state.loading) {
      _cubit.load(
        HistoryFilter(
          range: _range,
          search: _search.text,
          type: _type == 'all' ? null : _type,
          unpaidOnly: _unpaidOnly,
          paidOnly: _paidOnly,
          invoiceOnly: _invoiceOnly,
          allUnpaidDates: false,
        ),
        true,
      );
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context),
    child: Builder(
      builder: (context) => BlocBuilder<OrderHistoryCubit, OrderHistoryState>(
        bloc: _cubit,
        builder: (_, state) {
          final content = Padding(
            padding: const EdgeInsets.all(20),
            child: CustomScrollView(
              key: const PageStorageKey('order-history'),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.navigation != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 20),
                          child: widget.navigation,
                        ),
                      Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Past orders & receipts',
                                style: TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Paid and unpaid orders · Reprints never create a new sale',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF99A69B),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      AdminDateFilterBar(
                        preset: switch (_period) {
                          ReportPeriod.day => AdminDatePreset.day,
                          ReportPeriod.week => AdminDatePreset.week,
                          ReportPeriod.month => AdminDatePreset.month,
                          ReportPeriod.year => AdminDatePreset.year,
                          ReportPeriod.custom => AdminDatePreset.custom,
                        },
                        range: DateTimeRange(
                          start: _range.start,
                          end: _range.end,
                        ),
                        showAllDates: false,
                        onChanged: (preset, value) {
                          setState(() {
                            if (value != null) {
                              _range = ReportRange(value.start, value.end);
                              _period = switch (preset) {
                                AdminDatePreset.day => ReportPeriod.day,
                                AdminDatePreset.week => ReportPeriod.week,
                                AdminDatePreset.month => ReportPeriod.month,
                                AdminDatePreset.year => ReportPeriod.year,
                                _ => ReportPeriod.custom,
                              };
                            }
                          });
                          _apply();
                        },
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final status in [
                            'All orders',
                            'Paid',
                            'Unpaid',
                            'Invoices',
                          ])
                            Builder(
                              builder: (context) {
                                final palette = PosPalette.of(context);
                                final selected = switch (status) {
                                  'Paid' => _paidOnly,
                                  'Unpaid' => _unpaidOnly,
                                  'Invoices' => _invoiceOnly,
                                  _ =>
                                    !_paidOnly && !_unpaidOnly && !_invoiceOnly,
                                };
                                return AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  curve: Curves.easeOutCubic,
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? palette.accent.withValues(
                                            alpha: palette.dark ? .24 : .14,
                                          )
                                        : palette.panel,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: selected
                                          ? palette.accent.withValues(
                                              alpha: .58,
                                            )
                                          : palette.border,
                                    ),
                                  ),
                                  child: ChoiceChip(
                                    label: Text(status),
                                    selected: selected,
                                    showCheckmark: true,
                                    checkmarkColor: palette.accent,
                                    backgroundColor: Colors.transparent,
                                    selectedColor: Colors.transparent,
                                    side: BorderSide.none,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    labelStyle: TextStyle(
                                      color: selected
                                          ? palette.accent
                                          : Theme.of(
                                              context,
                                            ).colorScheme.onSurface,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      fontSize: 13,
                                    ),
                                    labelPadding: const EdgeInsets.symmetric(
                                      horizontal: 3,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    onSelected: (_) {
                                      setState(() {
                                        _paidOnly = status == 'Paid';
                                        _unpaidOnly = status == 'Unpaid';
                                        _invoiceOnly = status == 'Invoices';
                                      });
                                      _apply();
                                    },
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                      if (_unpaidOnly && _unpaidSummaryFuture != null) ...[
                        const SizedBox(height: 12),
                        FutureBuilder<UnpaidBillsSummary>(
                          future: _unpaidSummaryFuture,
                          builder: (context, snapshot) {
                            if (snapshot.hasError) {
                              return const Text(
                                'Unpaid summary unavailable. Refresh to retry.',
                                style: TextStyle(color: Colors.orangeAccent),
                              );
                            }
                            if (!snapshot.hasData) {
                              return const LinearProgressIndicator(
                                minHeight: 2,
                              );
                            }
                            final summary = snapshot.data!;
                            return Card(
                              color: PosPalette.of(context).panel,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(
                                  color: PosPalette.of(context).border,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Wrap(
                                  spacing: 24,
                                  runSpacing: 8,
                                  children: [
                                    Text(
                                      '${summary.count} unpaid bills (all dates)',
                                    ),
                                    Text(
                                      'Outstanding (all dates) ${money(summary.totalCents)}',
                                    ),
                                    Text(
                                      summary.oldestDate == null
                                          ? 'Oldest: none'
                                          : 'Oldest: ${BusinessDate.iso(summary.oldestDate!)} · ${summary.oldestAgeDays} days',
                                    ),
                                    Text(
                                      '${summary.over30DaysCount} older than 30 days',
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                      const SizedBox(height: 14),
                      LayoutBuilder(
                        builder: (_, box) {
                          final search = TextField(
                            controller: _search,
                            onChanged: (_) {
                              _debounce?.cancel();
                              _debounce = Timer(
                                const Duration(milliseconds: 350),
                                _apply,
                              );
                            },
                            onSubmitted: (_) => _apply(),
                            decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.search),
                              hintText: 'Receipt #, order UUID or order type',
                            ),
                          );
                          final types = PosSelectField<String>(
                            label: 'Order type',
                            value: _type,
                            options: const [
                              PosSelectOption('all', 'All types', Icons.apps),
                              PosSelectOption(
                                'takeaway',
                                'Takeaway',
                                Icons.takeout_dining_outlined,
                              ),
                              PosSelectOption(
                                'dining',
                                'Dining',
                                Icons.restaurant_outlined,
                              ),
                              PosSelectOption(
                                'party',
                                'Party',
                                Icons.celebration_outlined,
                              ),
                            ],
                            onChanged: (value) {
                              setState(() => _type = value);
                              _apply();
                            },
                          );
                          return box.maxWidth >= 650
                              ? Row(
                                  children: [
                                    Expanded(child: search),
                                    const SizedBox(width: 12),
                                    SizedBox(width: 210, child: types),
                                  ],
                                )
                              : Column(
                                  children: [
                                    search,
                                    const SizedBox(height: 12),
                                    types,
                                  ],
                                );
                        },
                      ),
                      const SizedBox(height: 14),
                      if (!state.loading)
                        Text(
                          '${state.orders.length} orders loaded${state.hasMore ? ' · more available' : ''}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF99A69B),
                          ),
                        ),
                      const SizedBox(height: 10),
                      if (state.loading && state.orders.isNotEmpty)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: LinearProgressIndicator(minHeight: 2),
                        ),
                    ],
                  ),
                ),
                if (state.orders.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: state.loading
                        ? const Center(child: CircularProgressIndicator())
                        : state.orders.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.receipt_long_outlined,
                                  size: 40,
                                  color: Colors.grey,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  state.error ??
                                      'No orders match these filters.',
                                  textAlign: TextAlign.center,
                                ),
                                if (state.error != null)
                                  TextButton(
                                    onPressed: _apply,
                                    child: const Text('Retry'),
                                  ),
                              ],
                            ),
                          )
                        : const SizedBox.shrink(),
                  )
                else
                  SliverList.separated(
                    itemCount: state.orders.length + 1,
                    separatorBuilder: (_, index) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      if (index == state.orders.length) {
                        return Column(
                          children: [
                            if (state.error != null)
                              Text(
                                state.error!,
                                style: const TextStyle(
                                  color: Colors.orangeAccent,
                                ),
                              ),
                            if (state.hasMore)
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: OutlinedButton(
                                  onPressed: state.loadingMore
                                      ? null
                                      : _cubit.more,
                                  child: Text(
                                    state.loadingMore
                                        ? 'Loading…'
                                        : 'Load more',
                                  ),
                                ),
                              ),
                          ],
                        );
                      }
                      final order = state.orders[index];
                      return Card(
                        color: PosPalette.of(context).panel,
                        elevation: 0,
                        clipBehavior: Clip.antiAlias,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: PosPalette.of(context).border,
                          ),
                        ),
                        child: InkWell(
                          onTap: () => showPosDialog<void>(
                            context: context,
                            builder: (_) => order.isUnpaid
                                ? _UnpaidHistoryDialog(
                                    order: order,
                                    repository: _repository,
                                    onSettled: _apply,
                                  )
                                : OrderDetailDialog(
                                    orderId: order.id,
                                    repository: _repository,
                                    onCorrected: _apply,
                                  ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: LayoutBuilder(
                              builder: (_, box) {
                                final identity = Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      order.isCustomerInvoice
                                          ? 'Invoice ${order.invoiceNumber}'
                                          : 'Order ${order.displayNumber}',
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      order.id,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: Color(0xFF99A69B),
                                      ),
                                    ),
                                    if (order.isCustomerInvoice &&
                                        order.customerName != null)
                                      Text(
                                        '${order.customerName} · Due ${order.dueDate ?? '—'}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                  ],
                                );
                                if (box.maxWidth >= 900) {
                                  return Row(
                                    children: [
                                      Expanded(flex: 3, child: identity),
                                      Expanded(
                                        flex: 2,
                                        child: Text(
                                          sriLankaDateTime(order.createdAt),
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ),
                                      Expanded(child: Text(order.type)),
                                      Expanded(
                                        child: Text(
                                          order.isUnpaid
                                              ? 'UNPAID'
                                              : 'PAID · ${order.payment}',
                                        ),
                                      ),
                                      Text(
                                        money(order.totalCents),
                                        style: const TextStyle(
                                          color: AppTheme.posGreen,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      const Icon(Icons.chevron_right),
                                    ],
                                  );
                                }
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    identity,
                                    const SizedBox(height: 10),
                                    Text(
                                      '${sriLankaDateTime(order.createdAt)} · ${order.type} · ${order.isUnpaid ? 'UNPAID' : 'PAID · ${order.payment}'}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF99A69B),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            money(order.totalCents),
                                            style: const TextStyle(
                                              fontSize: 18,
                                              color: AppTheme.posGreen,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        const Icon(Icons.chevron_right),
                                      ],
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          );
          if (widget.embedded) return content;
          return Scaffold(
            appBar: AppBar(
              title: const Text(
                'ADMIN · ORDER HISTORY',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              actions: [
                IconButton(
                  tooltip: 'Refresh orders',
                  onPressed: state.loading ? null : _apply,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            body: content,
          );
        },
      ),
    ),
  );
}
