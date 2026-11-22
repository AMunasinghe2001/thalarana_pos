import 'package:flutter/material.dart';
import '../../../core/data/app_data_sync.dart';
import '../../../core/widgets/pos_date_picker.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_theme.dart';
import '../data/business_report.dart';
import '../data/daily_summary_repository.dart';
import 'daily_summary_cubit.dart';
import 'daily_summary_dashboard.dart';

class DailySummaryPage extends StatefulWidget {
  const DailySummaryPage({
    super.key,
    this.repository,
    this.embedded = false,
    this.navigation,
  });
  final DailySummaryRepository? repository;
  final bool embedded;
  final Widget? navigation;
  @override
  State<DailySummaryPage> createState() => DailySummaryPageState();
}

class DailySummaryPageState extends State<DailySummaryPage> {
  late final AppAutoRefresh _autoRefresh;
  late final _cubit = DailySummaryCubit(
    widget.repository ?? DailySummaryRepository(Supabase.instance.client),
  );
  @override
  void initState() {
    super.initState();
    _autoRefresh = AppAutoRefresh(
      areas: {AppDataArea.orders},
      refresh: () => _cubit.load(null, true),
      canRefresh: () => mounted,
      canPoll: () => mounted && !_cubit.state.loading,
    );
    _cubit.load();
  }

  @override
  void dispose() {
    _autoRefresh.dispose();
    _cubit.close();
    super.dispose();
  }

  Future<void> refresh() => _cubit.load(null, true);

  Future<void> _pick(BuildContext context) async {
    final selected = await showPosDatePicker(
      context: context,
      initialDate: _cubit.state.date,
      firstDate: DateTime(2000),
      lastDate: BusinessDate.today(),
      helpText: 'Choose a business day',
    );
    if (mounted && selected != null) await _cubit.load(selected);
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.pos,
    child: Builder(
      builder: (context) => BlocBuilder<DailySummaryCubit, DailySummaryState>(
        bloc: _cubit,
        builder: (_, state) => Scaffold(
          appBar: widget.embedded
              ? null
              : AppBar(
                  title: const Text(
                    'DAILY SALES SUMMARY',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                    ),
                  ),
                  actions: [
                    IconButton(
                      tooltip: 'Refresh daily summary',
                      onPressed: state.loading
                          ? null
                          : () => _cubit.load(null, true),
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.navigation != null) ...[
                  widget.navigation!,
                  const SizedBox(height: 16),
                ],
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Daily sales summary',
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 6),
                        Text(
                          'Completed sales • Asia/Colombo business day',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF99A69B),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Previous day',
                      onPressed: state.date.isAfter(DateTime.utc(2000))
                          ? () => _cubit.load(
                              state.date.subtract(const Duration(days: 1)),
                            )
                          : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _pick(context),
                      icon: const Icon(Icons.calendar_month_outlined),
                      label: Text(BusinessDate.iso(state.date)),
                    ),
                    IconButton(
                      tooltip: 'Next day',
                      onPressed: state.date.isBefore(BusinessDate.today())
                          ? () => _cubit.load(
                              state.date.add(const Duration(days: 1)),
                            )
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                    FilledButton.icon(
                      onPressed: () => _cubit.load(BusinessDate.today()),
                      icon: const Icon(Icons.today_outlined),
                      label: const Text('Today'),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (state.loading && state.summary == null)
                  const Padding(
                    padding: EdgeInsets.all(60),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (state.error != null && state.summary == null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.error_outline,
                            color: Colors.orangeAccent,
                          ),
                          const SizedBox(height: 12),
                          Text(state.error!, textAlign: TextAlign.center),
                          TextButton(
                            onPressed: () => _cubit.load(),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (state.summary != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (state.loading)
                        const LinearProgressIndicator(minHeight: 2),
                      DailySummaryDashboard(summary: state.summary!),
                    ],
                  ),
                const SizedBox(height: 16),
                const Text(
                  'Sales totals are after discounts. Cancelled orders are excluded. Cash sales are not the physical drawer balance: opening float, cash movements, refunds and counted cash are not reconciled here. No sales history is reset.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.6,
                    color: Color(0xFF99A69B),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
