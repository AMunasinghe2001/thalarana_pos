import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../accounts/data/accounts_repository.dart';
import '../../../accounts/data/business_report.dart';
import '../../../accounts/presentation/business_date_controls.dart';
import '../business_trend_chart.dart';
import 'report_widgets.dart';

class FinanceReportPage extends StatefulWidget {
  const FinanceReportPage({super.key, this.repository});
  final AccountsRepository? repository;

  @override
  State<FinanceReportPage> createState() => FinanceReportPageState();
}

class FinanceReportPageState extends State<FinanceReportPage> {
  late final AccountsRepository _repo =
      widget.repository ?? AccountsRepository(Supabase.instance.client);

  ReportPeriod _period = ReportPeriod.month;
  late ReportRange _range = ReportRange.forPeriod(
    ReportPeriod.month,
    BusinessDate.today(),
  );
  bool _loading = true;
  bool _pdfPreview = true;
  String? _error;
  BusinessReport? _report;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final report = await _repo.fetch(_range);
      if (!mounted) return;
      setState(() {
        _report = report;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = accountsError(e);
        _loading = false;
      });
    }
  }

  Future<void> _exportPdf() async {
    final report = _report;
    if (report == null) return;
    final path = await exportReportPdf(
      filePrefix: 'finance_report',
      title: 'Income & Expenses (P&L) Report',
      subtitle:
          'Period: ${BusinessDate.iso(_range.start)} to ${BusinessDate.iso(_range.end)}',
      kpis: [
        ('Net Sales', money(report.sales)),
        ('Other Income', money(report.income)),
        ('Total Expenses', money(report.expense)),
        ('Net Balance', money(report.net)),
      ],
      tableHeaders: const ['Date', 'Type', 'Category', 'Note', 'Amount'],
      tableRows: [
        for (final entry in report.entries)
          [
            BusinessDate.iso(entry.date),
            entry.type.toUpperCase(),
            entry.category,
            entry.note,
            money(entry.amountCents),
          ],
      ],
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('PDF saved: $path')));
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final maxExpense = report == null || report.expenses.isEmpty
        ? 1
        : report.expenses
              .map((e) => e.amountCents)
              .reduce((a, b) => a > b ? a : b);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Income & Expenses (P&L) Report',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                ),
              ),
              ReportViewToggle(
                pdfPreview: _pdfPreview,
                onChanged: (v) => setState(() => _pdfPreview = v),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: report == null ? null : _exportPdf,
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('Export PDF'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          BusinessDateControls(
            period: _period,
            range: _range,
            onChanged: (period, range) {
              setState(() {
                _period = period;
                _range = range;
              });
              refresh();
            },
          ),
          const SizedBox(height: 18),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.redAccent))
          else if (report != null && _pdfPreview)
            ReportPaperPreview(
              reportTitle: 'Income & Expenses (P&L) Report',
              subtitle:
                  'Period: ${BusinessDate.iso(_range.start)} to ${BusinessDate.iso(_range.end)}',
              kpis: [
                ('Net Sales', money(report.sales)),
                ('Other Income', money(report.income)),
                ('Expenses', money(report.expense)),
                ('Net Balance', money(report.net)),
              ],
              columns: const ['Date', 'Type', 'Category', 'Note', 'Amount'],
              rows: [
                for (final entry in report.entries)
                  [
                    BusinessDate.iso(entry.date),
                    entry.type.toUpperCase(),
                    entry.category,
                    entry.note.isEmpty ? '-' : entry.note,
                    money(entry.amountCents),
                  ],
              ],
            )
          else if (report != null) ...[
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                ReportKpiCard(
                  label: 'Net Sales',
                  value: money(report.sales),
                  icon: Icons.payments_outlined,
                ),
                ReportKpiCard(
                  label: 'Other Income',
                  value: money(report.income),
                  icon: Icons.add_circle_outline,
                  color: Colors.lightBlueAccent,
                ),
                ReportKpiCard(
                  label: 'Expenses',
                  value: money(report.expense),
                  icon: Icons.account_balance_wallet_outlined,
                  color: Colors.orangeAccent,
                ),
                ReportKpiCard(
                  label: 'Net Balance',
                  value: money(report.net),
                  icon: Icons.balance_rounded,
                  color: report.net < 0 ? Colors.redAccent : AppTheme.posGreen,
                ),
              ],
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppTheme.posPanel,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: .06)),
              ),
              child: BusinessTrendChart(
                points: report.trend,
                hourly: _range.bucket == 'hour',
                monthly: _range.bucket == 'month',
              ),
            ),
            const SizedBox(height: 18),
            ReportBarChartCard(
              title: 'Expenses by Category',
              subtitle: 'Top expense categories in the selected period',
              items: [
                for (final e in report.expenses)
                  ReportBarItem(
                    label: '${e.label} (${e.count})',
                    valueLabel: money(e.amountCents),
                    fraction: maxExpense == 0 ? 0 : e.amountCents / maxExpense,
                    color: Colors.orangeAccent,
                  ),
              ],
            ),
            const SizedBox(height: 18),
            ReportTableCard(
              title: 'Income & Expense Entries',
              columns: const ['Date', 'Type', 'Category', 'Note', 'Amount'],
              rows: [
                for (final entry in report.entries)
                  [
                    BusinessDate.iso(entry.date),
                    entry.type.toUpperCase(),
                    entry.category,
                    entry.note.isEmpty ? '-' : entry.note,
                    money(entry.amountCents),
                  ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
