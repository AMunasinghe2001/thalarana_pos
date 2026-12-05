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

/// Each side of the ledger has date, description, and amount cells.
List<List<String>> financeLedgerRows(
  BusinessReport report, {
  List<FinanceEntry>? entries,
}) {
  final ledgerEntries = entries ?? report.entries;
  final incomeRows = <List<String>>[
    ['-', 'POS sales (period total)', money(report.sales)],
    for (final entry in ledgerEntries.where(
      (entry) => entry.type == 'income' && !entry.voided,
    ))
      [BusinessDate.iso(entry.date), entry.category, money(entry.amountCents)],
  ];
  final expenseRows = <List<String>>[
    for (final entry in ledgerEntries.where(
      (entry) => entry.type == 'expense' && !entry.voided,
    ))
      [BusinessDate.iso(entry.date), entry.category, money(entry.amountCents)],
  ];
  return List.generate(
    incomeRows.length > expenseRows.length
        ? incomeRows.length
        : expenseRows.length,
    (index) => [
      ...(index < incomeRows.length ? incomeRows[index] : const ['', '', '']),
      ...(index < expenseRows.length ? expenseRows[index] : const ['', '', '']),
    ],
  );
}

List<String> financeLedgerTotals(BusinessReport report) => [
  '',
  'Total income (period)',
  money(report.sales + report.income),
  '',
  'Total expenses (period)',
  money(report.expense),
];

List<String> financeLedgerBalance(BusinessReport report) => [
  '',
  report.net < 0
      ? 'Loss / Deficit (period)'
      : report.net == 0
      ? 'Balanced (period)'
      : 'Profit / Surplus (period)',
  money(report.net),
  '',
  '',
  '',
];

const financeLedgerNote =
    'POS sales is the period total. The ledger includes all non-voided finance entries in the selected period.';

class IncomeExpensePaperPreview extends StatelessWidget {
  const IncomeExpensePaperPreview({
    super.key,
    required this.report,
    required this.range,
  });
  final BusinessReport report;
  final ReportRange range;

  @override
  Widget build(BuildContext context) {
    final income = report.entries.where((e) => e.type == 'income').toList();
    final expenses = report.entries.where((e) => e.type == 'expense').toList();
    final totalIncome = report.sales + report.income;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.black87, fontSize: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'THAL ARANA RESTAURANT',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const Text(
              'INCOME & EXPENSES (P&L) REPORT',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.black54,
              ),
            ),
            const Divider(color: Colors.black54, thickness: 1, height: 22),
            Text(
              'Period: ${BusinessDate.iso(range.start)} to ${BusinessDate.iso(range.end)}',
              style: const TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (context, box) {
                final incomeTable = _LedgerTable(
                  title: 'INCOME',
                  color: const Color(0xFF147A49),
                  rows: [
                    ['POS sales', money(report.sales)],
                    for (final e in income) [e.category, money(e.amountCents)],
                  ],
                  totalLabel: 'Total income',
                  total: money(totalIncome),
                );
                final expenseTable = _LedgerTable(
                  title: 'EXPENSES',
                  color: const Color(0xFFB44A35),
                  rows: [
                    for (final e in expenses)
                      [e.category, money(e.amountCents)],
                  ],
                  totalLabel: 'Total expenses',
                  total: money(report.expense),
                );
                return box.maxWidth >= 720
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: incomeTable),
                          const SizedBox(width: 18),
                          Expanded(child: expenseTable),
                        ],
                      )
                    : Column(
                        children: [
                          incomeTable,
                          const SizedBox(height: 18),
                          expenseTable,
                        ],
                      );
              },
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              color: report.net >= 0
                  ? const Color(0xFFE6F4EA)
                  : const Color(0xFFFFE9E7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Total income ${money(totalIncome)}  -  Total expenses ${money(report.expense)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    report.net >= 0
                        ? 'PROFIT: ${money(report.net)}'
                        : 'LOSS: ${money(report.net.abs())}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: report.net >= 0
                          ? const Color(0xFF147A49)
                          : const Color(0xFFB44A35),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LedgerTable extends StatelessWidget {
  const _LedgerTable({
    required this.title,
    required this.color,
    required this.rows,
    required this.totalLabel,
    required this.total,
  });
  final String title, totalLabel, total;
  final Color color;
  final List<List<String>> rows;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        padding: const EdgeInsets.all(10),
        color: color,
        child: Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      Table(
        border: TableBorder.all(color: Colors.black26),
        columnWidths: const {0: FlexColumnWidth(4), 1: FlexColumnWidth(2)},
        children: [
          const TableRow(
            decoration: BoxDecoration(color: Color(0xFFEEEEEE)),
            children: [
              Padding(
                padding: EdgeInsets.all(7),
                child: Text(
                  'Details',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Padding(
                padding: EdgeInsets.all(7),
                child: Text(
                  'Amount',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          for (var rowIndex = 0; rowIndex < rows.length; rowIndex++)
            TableRow(
              decoration: BoxDecoration(color: reportPreviewRowColor(rowIndex)),
              children: [
                Padding(
                  padding: const EdgeInsets.all(7),
                  child: Text(
                    rows[rowIndex][0],
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(7),
                  child: Text(rows[rowIndex][1], textAlign: TextAlign.right),
                ),
              ],
            ),
          TableRow(
            decoration: const BoxDecoration(color: Color(0xFFEEEEEE)),
            children: [
              Padding(
                padding: const EdgeInsets.all(7),
                child: Text(
                  totalLabel,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(7),
                child: Text(
                  total,
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

class FinanceReportPageState extends State<FinanceReportPage> {
  late final AccountsRepository _repo =
      widget.repository ?? AccountsRepository(Supabase.instance.client);

  ReportPeriod _period = ReportPeriod.day;
  late ReportRange _range = ReportRange.forPeriod(
    ReportPeriod.day,
    BusinessDate.today(),
  );
  bool _loading = true;
  final bool _pdfPreview = true;
  String? _error;
  BusinessReport? _report;
  List<FinanceEntry> _ledgerEntries = const [];
  int _request = 0;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    final request = ++_request;
    final range = _range;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object>([
        _repo.fetch(range),
        _repo.fetchFinanceEntries(range),
      ]);
      if (!mounted || request != _request) return;
      setState(() {
        _report = results[0] as BusinessReport;
        _ledgerEntries = results[1] as List<FinanceEntry>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = accountsError(e);
        _loading = false;
      });
    }
  }

  Future<void> _exportPdf() async {
    final report = _report;
    if (report == null) return;
    final totalIncome = report.sales + report.income;
    final ledgerRows = financeLedgerRows(report, entries: _ledgerEntries);
    final path = await exportReportPdf(
      filePrefix: 'finance_report',
      title: 'Income & Expenses (P&L) Report',
      subtitle:
          'Period: ${BusinessDate.iso(_range.start)} to ${BusinessDate.iso(_range.end)}',
      kpis: [
        ('Sales Income', money(report.sales)),
        ('Other Income', money(report.income)),
        ('Total Income', money(totalIncome)),
        ('Total Expenses', money(report.expense)),
        (report.net >= 0 ? 'Profit' : 'Loss', money(report.net.abs())),
      ],
      chartSections: _financeChartSections(report),
      tableHeaders: const [
        'Date',
        'Income details',
        'Amount',
        'Date',
        'Expense details',
        'Amount',
      ],
      tableRows: ledgerRows,
      tableNote: financeLedgerNote,
      totalRow: financeLedgerTotals(report),
      balanceRow: financeLedgerBalance(report),
      balanceIsLoss: report.net < 0,
      chartTitle: 'Expenses by Category',
      chartItems: _expenseChartItems(report),
    );
    if (path == null) return;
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
              FilledButton.icon(
                onPressed: _loading || _error != null || report == null
                    ? null
                    : _exportPdf,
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
                ('Sales Income', money(report.sales)),
                ('Other Income', money(report.income)),
                ('Total Income', money(report.sales + report.income)),
                ('Total Expenses', money(report.expense)),
                (report.net >= 0 ? 'Profit' : 'Loss', money(report.net.abs())),
              ],
              columns: const [
                'Date',
                'Income details',
                'Amount',
                'Date',
                'Expense details',
                'Amount',
              ],
              rows: financeLedgerRows(report, entries: _ledgerEntries),
              tableNote: financeLedgerNote,
              totalRow: financeLedgerTotals(report),
              balanceRow: financeLedgerBalance(report),
              balanceIsLoss: report.net < 0,
              chartTitle: 'Expenses by Category',
              chartItems: _expenseChartItems(report),
              chartSections: _financeChartSections(report),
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
            ReportChartVisibility(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: PosPalette.of(context).panel,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: PosPalette.of(context).border),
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
                          fraction: maxExpense == 0
                              ? 0
                              : e.amountCents / maxExpense,
                          color: Colors.orangeAccent,
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                ],
              ),
            ),
            ReportTableCard(
              title: 'Income & Expense Entries',
              columns: const ['Date', 'Type', 'Category', 'Note', 'Amount'],
              rows: [
                for (final entry in _ledgerEntries)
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

  List<ReportBarItem> _expenseChartItems(BusinessReport report) {
    final maximum = report.expenses.isEmpty
        ? 1
        : report.expenses
              .map((e) => e.amountCents)
              .reduce((a, b) => a > b ? a : b);
    return [
      for (final expense in report.expenses)
        ReportBarItem(
          label: '${expense.label} (${expense.count})',
          valueLabel: money(expense.amountCents),
          fraction: expense.amountCents / maximum,
          color: Colors.orangeAccent,
        ),
    ];
  }

  List<ReportChartSection> _financeChartSections(BusinessReport report) {
    final income = report.sales + report.income;
    final maximum = [
      income,
      report.expense,
      report.net.abs(),
    ].reduce((a, b) => a > b ? a : b);
    return [
      ReportChartSection(
        title: 'Income vs Expenses & Result',
        items: [
          ReportBarItem(
            label: 'Total income',
            valueLabel: money(income),
            fraction: income / (maximum == 0 ? 1 : maximum),
          ),
          ReportBarItem(
            label: 'Total expenses',
            valueLabel: money(report.expense),
            fraction: report.expense / (maximum == 0 ? 1 : maximum),
            color: Colors.orangeAccent,
          ),
          ReportBarItem(
            label: report.net >= 0 ? 'Profit' : 'Loss',
            valueLabel: money(report.net.abs()),
            fraction: report.net.abs() / (maximum == 0 ? 1 : maximum),
            color: report.net >= 0 ? AppTheme.posGreen : Colors.redAccent,
          ),
        ],
      ),
    ];
  }
}
