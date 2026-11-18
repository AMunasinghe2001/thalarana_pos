import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_date_picker.dart';
import '../data/accounts_repository.dart';
import '../data/business_report.dart';
import 'accounts_cubit.dart';
import 'finance_entry_dialog.dart';
import 'report_dashboard.dart';
import '../../orders/presentation/order_history_page.dart';

class AccountsPage extends StatefulWidget {
  const AccountsPage({super.key, this.repository});
  final AccountsRepository? repository;
  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  late final _repository =
      widget.repository ?? AccountsRepository(Supabase.instance.client);
  late final _cubit = AccountsCubit(_repository);
  ReportPeriod _period = ReportPeriod.day;
  DateTime _anchor = BusinessDate.today();
  bool _voiding = false;
  @override
  void initState() {
    super.initState();
    _cubit.load();
  }

  @override
  void dispose() {
    _cubit.close();
    super.dispose();
  }

  Future<void> _pick(BuildContext context, ReportPeriod period) async {
    if (period == ReportPeriod.custom) {
      final range = await showDateRangePicker(
        context: context,
        builder: AppTheme.datePickerBuilder,
        // A week selected at a year boundary can straddle the picker limits.
        firstDate: DateTime(1999),
        lastDate: BusinessDate.calendarEnd,
        selectableDayPredicate: BusinessDate.selectableRangeDay,
        initialDateRange: DateTimeRange(
          start: _cubit.state.range.start.isAfter(BusinessDate.today())
              ? BusinessDate.today()
              : _cubit.state.range.start,
          end: _cubit.state.range.end.isAfter(BusinessDate.today())
              ? BusinessDate.today()
              : _cubit.state.range.end,
        ),
      );
      if (!mounted || range == null) return;
      if (range.end.difference(range.start).inDays > 3660) {
        _message('Choose a period of 10 years or less.');
        return;
      }
      setState(() => _period = period);
      _cubit.load(ReportRange(range.start, range.end));
    } else {
      final date = await showPosDatePicker(
        context: context,
        helpText: 'Pick any date in the ${period.name}',
        initialDate: _anchor.isAfter(BusinessDate.today())
            ? BusinessDate.today()
            : _anchor,
        firstDate: DateTime(2000),
        lastDate: BusinessDate.today(),
      );
      if (!mounted || date == null) return;
      setState(() {
        _period = period;
        _anchor = BusinessDate.date(date);
      });
      _cubit.load(ReportRange.forPeriod(period, _anchor));
    }
  }

  void _preset(ReportPeriod period) {
    setState(() {
      _period = period;
      _anchor = BusinessDate.today();
    });
    _cubit.load(ReportRange.forPeriod(period, _anchor));
  }

  void _step(int step) {
    final next = switch (_period) {
      ReportPeriod.day => _anchor.add(Duration(days: step)),
      ReportPeriod.week => _anchor.add(Duration(days: 7 * step)),
      ReportPeriod.month => DateTime.utc(_anchor.year, _anchor.month + step),
      ReportPeriod.year => DateTime.utc(_anchor.year + step),
      ReportPeriod.custom => _anchor,
    };
    if (next.year < 2000 ||
        ReportRange.forPeriod(
          _period,
          next,
        ).start.isAfter(BusinessDate.today())) {
      _message('Choose a date from 2000 through today.');
      return;
    }
    _anchor = next;
    setState(() {});
    _cubit.load(ReportRange.forPeriod(_period, _anchor));
  }

  void _message(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _add(String type) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => FinanceEntryDialog(
        repository: _repository,
        type: type,
        onSaved: () {
          if (mounted) {
            _cubit.load();
            _message('Entry saved. Report refreshed for its selected period.');
          }
        },
      ),
    );
  }

  Future<void> _void(BuildContext context, FinanceEntry entry) async {
    if (_voiding) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Void this entry?'),
        content: Text(
          '${entry.category}: ${money(entry.amountCents)}\nThis entry will stay in history but stop affecting totals.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Void entry'),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    setState(() => _voiding = true);
    try {
      await _repository.voidEntry(entry.id);
      if (mounted) await _cubit.load();
    } catch (e) {
      _message(accountsError(e));
    } finally {
      if (mounted) setState(() => _voiding = false);
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.pos,
    child: Builder(
      builder: (context) => BlocBuilder<AccountsCubit, AccountsState>(
        bloc: _cubit,
        builder: (_, state) => Scaffold(
          appBar: AppBar(
            title: const Text(
              'ADMIN · SALES & ACCOUNTS',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
            actions: [
              if (MediaQuery.sizeOf(context).width >= 760)
                TextButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const OrderHistoryPage(),
                    ),
                  ),
                  icon: const Icon(Icons.history_rounded),
                  label: const Text('Order History'),
                )
              else
                IconButton(
                  tooltip: 'Order History',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const OrderHistoryPage(),
                    ),
                  ),
                  icon: const Icon(Icons.history_rounded),
                ),
              IconButton(
                tooltip: 'Refresh report',
                onPressed: state.loading ? null : () => _cubit.load(),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Business overview',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 6),
                        Text(
                          'Sales, other income and expenses · Sri Lanka time',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF99A69B),
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _add('income'),
                          icon: const Icon(Icons.add_circle_outline),
                          label: const Text('Other income'),
                        ),
                        FilledButton.icon(
                          onPressed: () => _add('expense'),
                          icon: const Icon(Icons.remove_circle_outline),
                          label: const Text('Add expense'),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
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
                        selected: _period == period,
                        onSelected: (_) => _preset(period),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => _pick(context, ReportPeriod.custom),
                      icon: const Icon(Icons.date_range),
                      label: const Text('Custom range'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_period != ReportPeriod.custom)
                      IconButton(
                        tooltip: 'Previous period',
                        onPressed: _voiding ? null : () => _step(-1),
                        icon: const Icon(Icons.chevron_left),
                      ),
                    Text(
                      '${BusinessDate.iso(state.range.start)}  →  ${BusinessDate.iso(state.range.end)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (_period != ReportPeriod.custom) ...[
                      IconButton(
                        tooltip: 'Next period',
                        onPressed:
                            _voiding ||
                                !state.range.end.isBefore(BusinessDate.today())
                            ? null
                            : () => _step(1),
                        icon: const Icon(Icons.chevron_right),
                      ),
                      TextButton.icon(
                        onPressed: () => _pick(context, _period),
                        icon: const Icon(Icons.edit_calendar),
                        label: Text('Choose ${_period.name}'),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                if (state.loading)
                  const Padding(
                    padding: EdgeInsets.all(60),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (state.error != null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Text(state.error!, textAlign: TextAlign.center),
                          TextButton(
                            onPressed: () => _cubit.load(),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (state.report != null)
                  ReportDashboard(
                    report: state.report!,
                    monthly: state.range.bucket == 'month',
                    onVoid: _voiding ? null : (entry) => _void(context, entry),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
