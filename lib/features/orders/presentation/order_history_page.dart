import 'dart:async';
import '../../../core/data/app_data_sync.dart';
import 'package:flutter/material.dart';
import '../../../core/widgets/pos_date_picker.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/presentation/business_time.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_select_field.dart';
import '../../accounts/data/business_report.dart';
import '../data/order_history_repository.dart';
import '../../pos/data/repositories/unpaid_bill_repository.dart';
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

class _UnpaidHistoryDialog extends StatelessWidget {
  const _UnpaidHistoryDialog({required this.order, required this.repository});
  final PastOrder order;
  final OrderHistoryRepository repository;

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
    data: Theme.of(context),
    child: AlertDialog(
      title: Text('Order #${order.number} · Unpaid'),
      content: SizedBox(
        width: 580,
        child: FutureBuilder<({Map<String, dynamic>? bill, List<Map<String, dynamic>> edits})>(
          future: _load(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Text('Could not load order details: ${snapshot.error}');
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final bill = snapshot.data!.bill;
            if (bill == null) {
              return const Text(
                'This order has been paid. Close and refresh Order History.',
              );
            }
            final items = bill['display_items'] as List;
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${sriLankaDateTime(order.createdAt)} · ${order.type.toUpperCase()}',
                  ),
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
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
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
  bool _allUnpaidDates = false;
  Future<UnpaidBillsSummary>? _unpaidSummaryFuture;
  ReportPeriod _period = ReportPeriod.day;
  DateTime _anchor = BusinessDate.today();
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
    if (_unpaidOnly) {
      _unpaidSummaryFuture = _repository.unpaidSummary();
    }
    _cubit.load(
      HistoryFilter(
        range: _range,
        search: _search.text,
        type: _type == 'all' ? null : _type,
        unpaidOnly: _unpaidOnly,
        allUnpaidDates: _allUnpaidDates,
      ),
    );
  }

  void showUnpaidOnly() {
    if (!mounted) return;
    setState(() {
      _unpaidOnly = true;
      _allUnpaidDates = true;
      _type = 'all';
      _search.clear();
    });
    _apply();
  }

  /// Allows the shared admin app bar to refresh this section without a second
  /// Scaffold/app bar. Repeated refresh taps do not stack identical requests.
  void refresh() {
    if (mounted && !_cubit.state.loading) {
      if (_unpaidOnly) {
        setState(() => _unpaidSummaryFuture = _repository.unpaidSummary());
      }
      _cubit.load(
        HistoryFilter(
          range: _range,
          search: _search.text,
          type: _type == 'all' ? null : _type,
          unpaidOnly: _unpaidOnly,
          allUnpaidDates: _allUnpaidDates,
        ),
        true,
      );
    }
  }

  Future<void> _pickRange(BuildContext context) async {
    final picked = await showDateRangePicker(
      context: context,
      builder: AppTheme.datePickerBuilder,
      firstDate: DateTime(1999),
      lastDate: BusinessDate.calendarEnd,
      selectableDayPredicate: BusinessDate.selectableRangeDay,
      initialDateRange: DateTimeRange(
        start: _range.start.isAfter(BusinessDate.today())
            ? BusinessDate.today()
            : _range.start,
        end: _range.end.isAfter(BusinessDate.today())
            ? BusinessDate.today()
            : _range.end,
      ),
    );
    if (!mounted || !context.mounted || picked == null) return;
    if (picked.end.difference(picked.start).inDays > 3660) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose a range of 10 years or less.')),
      );
      return;
    }
    setState(() {
      _period = ReportPeriod.custom;
      _range = ReportRange(picked.start, picked.end);
      _allUnpaidDates = false;
    });
    _apply();
  }

  void _preset(ReportPeriod period) {
    setState(() {
      _period = period;
      _anchor = BusinessDate.today();
      _range = ReportRange.forPeriod(period, _anchor);
      _allUnpaidDates = false;
    });
    _apply();
  }

  void _stepPeriod(int step) {
    if (_period == ReportPeriod.custom) return;
    final next = switch (_period) {
      ReportPeriod.day => _range.start.add(Duration(days: step)),
      ReportPeriod.week => _range.start.add(Duration(days: step * 7)),
      ReportPeriod.month => DateTime.utc(
        _range.start.year,
        _range.start.month + step,
      ),
      ReportPeriod.year => DateTime.utc(_range.start.year + step),
      ReportPeriod.custom => _anchor,
    };
    final range = ReportRange.forPeriod(_period, next);
    if (range.end.isBefore(DateTime.utc(2000)) ||
        range.start.isAfter(BusinessDate.today())) {
      return;
    }
    setState(() {
      _anchor = next;
      _range = range;
      _allUnpaidDates = false;
    });
    _apply();
  }

  Future<void> _choosePeriod(BuildContext context) async {
    if (_period == ReportPeriod.custom) {
      await _pickRange(context);
      return;
    }
    final date = await showPosDatePicker(
      context: context,
      helpText: 'Choose a date in the ${_period.name}',
      initialDate: _anchor.isAfter(BusinessDate.today())
          ? BusinessDate.today()
          : _anchor,
      firstDate: DateTime(1999),
      lastDate: BusinessDate.today(),
    );
    if (!mounted || date == null) return;
    setState(() {
      _anchor = BusinessDate.date(date);
      _range = ReportRange.forPeriod(_period, _anchor);
      _allUnpaidDates = false;
    });
    _apply();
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
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              SizedBox(height: 5),
                              Text(
                                'Paid and unpaid orders · Reprints never create a new sale',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF99A69B),
                                ),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => _pickRange(context),
                                icon: const Icon(Icons.date_range),
                                label: const Text('Custom range'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          FilterChip(
                            label: const Text('Unpaid only'),
                            selected: _unpaidOnly,
                            onSelected: (selected) {
                              setState(() {
                                _unpaidOnly = selected;
                                _allUnpaidDates = selected;
                              });
                              _apply();
                            },
                          ),
                          if (_unpaidOnly)
                            ChoiceChip(
                              label: const Text('All dates'),
                              selected: _allUnpaidDates,
                              backgroundColor: PosPalette.of(context).panel,
                              selectedColor: PosPalette.of(
                                context,
                              ).accent.withValues(alpha: .15),
                              side: BorderSide(
                                color: _allUnpaidDates
                                    ? PosPalette.of(
                                        context,
                                      ).accent.withValues(alpha: .4)
                                    : PosPalette.of(context).border,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              onSelected: (_) {
                                setState(() => _allUnpaidDates = true);
                                _apply();
                              },
                            ),
                          for (final period in ReportPeriod.values.where(
                            (p) => p != ReportPeriod.custom,
                          ))
                            ChoiceChip(
                              label: Text(switch (period) {
                                ReportPeriod.day => 'Today',
                                ReportPeriod.week => 'This week',
                                ReportPeriod.month => 'This month',
                                _ => 'This year',
                              }),
                              selected: !_allUnpaidDates && _period == period,
                              backgroundColor: PosPalette.of(context).panel,
                              selectedColor: PosPalette.of(
                                context,
                              ).accent.withValues(alpha: .15),
                              side: BorderSide(
                                color: !_allUnpaidDates && _period == period
                                    ? PosPalette.of(
                                        context,
                                      ).accent.withValues(alpha: .4)
                                    : PosPalette.of(context).border,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              onSelected: (_) => _preset(period),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (!_allUnpaidDates &&
                              _period != ReportPeriod.custom)
                            IconButton(
                              tooltip: 'Previous period',
                              onPressed: _range.start.year > 1999
                                  ? () => _stepPeriod(-1)
                                  : null,
                              icon: const Icon(Icons.chevron_left),
                            ),
                          Text(
                            _allUnpaidDates
                                ? 'All unpaid bill dates'
                                : '${BusinessDate.iso(_range.start)} → ${BusinessDate.iso(_range.end)}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: PosPalette.of(context).muted,
                            ),
                          ),
                          if (!_allUnpaidDates &&
                              _period != ReportPeriod.custom)
                            IconButton(
                              tooltip: 'Next period',
                              onPressed:
                                  _range.end.isBefore(BusinessDate.today())
                                  ? () => _stepPeriod(1)
                                  : null,
                              icon: const Icon(Icons.chevron_right),
                            ),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 44),
                            ),
                            onPressed: () => _choosePeriod(context),
                            icon: const Icon(Icons.edit_calendar_outlined),
                            label: Text(
                              _period == ReportPeriod.custom
                                  ? 'Edit range'
                                  : 'Choose ${_period.name}',
                            ),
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
                          onTap: () => showDialog<void>(
                            context: context,
                            builder: (_) => order.isUnpaid
                                ? _UnpaidHistoryDialog(
                                    order: order,
                                    repository: _repository,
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
                                      'Order ${order.displayNumber}',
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
