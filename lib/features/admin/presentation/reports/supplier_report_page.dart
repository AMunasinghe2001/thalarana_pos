import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/data/app_data_sync.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/pos_date_picker.dart';
import '../../../accounts/data/business_report.dart';
import '../../data/admin_profile_repository.dart';
import '../supplier_due_alerts_panel.dart';
import 'report_widgets.dart';
import 'supplier_report_data.dart';

enum _ReportMode { purchases, payments }

class SupplierReportPage extends StatefulWidget {
  const SupplierReportPage({super.key});
  @override
  State<SupplierReportPage> createState() => SupplierReportPageState();
}

class SupplierReportPageState extends State<SupplierReportPage> {
  bool _loading = true;
  String? _error;
  int _creditDays = kSupplierPaymentCreditDays;
  SupplierReportSnapshot _snapshot = const SupplierReportSnapshot([], []);
  _ReportMode _mode = _ReportMode.purchases;
  SupplierDatePreset _preset = SupplierDatePreset.all;
  DateTimeRange? _range;
  SupplierDateField _dateField = SupplierDateField.purchased;
  String? _supplierId;
  bool _newestFirst = true;
  late final AppAutoRefresh _autoRefresh;

  @override
  void initState() {
    super.initState();
    _autoRefresh = AppAutoRefresh(
      areas: {AppDataArea.suppliers},
      refresh: refresh,
      canRefresh: () => mounted && !_loading,
    );
    refresh();
  }

  @override
  void dispose() {
    _autoRefresh.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = Supabase.instance.client;
      final profile = await AdminProfileRepository(client).fetchProfile();
      final snapshot = await fetchSupplierReportSnapshot(
        client: client,
        creditDays: profile.supplierCreditDays,
      );
      if (!mounted) return;
      setState(() {
        _creditDays = profile.supplierCreditDays;
        _snapshot = snapshot;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _loading = false;
      });
    }
  }

  List<SupplierDueAlert> get _purchases => filterSupplierPurchases(
    _snapshot.purchases,
    range: _range,
    field: _dateField,
    supplierId: _supplierId,
    newestFirst: _newestFirst,
  );
  List<SupplierPaymentRecord> get _payments => filterSupplierPayments(
    _snapshot.payments,
    range: _range,
    supplierId: _supplierId,
    newestFirst: _newestFirst,
  );
  SupplierDueSummary get _dues => SupplierDueSummary(
    _purchases.where((row) => !row.isSettled).toList(growable: false),
  );

  String get _dateLabel => _mode == _ReportMode.payments
      ? 'Payment date'
      : _dateField == SupplierDateField.due
      ? 'Due date'
      : 'Purchased date';
  String get _periodLabel => _range == null
      ? 'All dates'
      : '${BusinessDate.iso(_range!.start)} to ${BusinessDate.iso(_range!.end)}';
  String get _supplierLabel {
    if (_supplierId == null) return 'All suppliers';
    for (final row in _snapshot.purchases) {
      if (row.supplierId == _supplierId) return row.supplierName;
    }
    return 'Selected supplier';
  }

  String get _title => _mode == _ReportMode.payments
      ? 'Supplier Payment History Report'
      : 'Supplier Dues & Purchases Report';
  String get _subtitle => _mode == _ReportMode.payments
      ? 'Payment date: $_periodLabel · $_supplierLabel · Current invoice balances'
      : '$_creditDays-day payment terms · $_dateLabel: $_periodLabel · $_supplierLabel · Current balances';
  String get _tableNote => _mode == _ReportMode.payments
      ? 'Current outstanding is the invoice balance now, not its balance on the payment date.'
      : 'Totals are for visible purchases. Outstanding = Total - Paid - Returns / Credits, floored at zero. Balances are current, even for earlier dates.';

  List<String> get _columns => _mode == _ReportMode.payments
      ? const [
          'Payment Date',
          'Supplier',
          'Purchase #',
          'Invoice',
          'Paid',
          'Method',
          'Reference / Note',
          'Current Outstanding',
        ]
      : const [
          'Supplier',
          'Purchase #',
          'Invoice',
          'Purchased',
          'Due Date',
          'Status',
          'Total',
          'Paid',
          'Returns / Credits',
          'Outstanding',
        ];
  List<List<String>> get _rows => _mode == _ReportMode.payments
      ? [
          for (final row in _payments)
            [
              BusinessDate.iso(row.paymentDate),
              row.supplierName,
              '#${row.purchaseNumber}',
              row.invoice.isEmpty ? '-' : row.invoice,
              money(row.amountCents),
              row.method.replaceAll('_', ' '),
              row.note.isEmpty ? '-' : row.note,
              money(row.currentOutstandingCents),
            ],
        ]
      : [
          for (final row in _purchases)
            [
              row.supplierName,
              '#${row.purchaseNumber}',
              row.supplierInvoice.isEmpty ? '-' : row.supplierInvoice,
              BusinessDate.iso(row.purchaseDate),
              BusinessDate.iso(row.dueDate),
              row.dueStatusLabel,
              money(row.totalCents),
              money(row.paidCents),
              money(row.adjustmentCents),
              money(row.outstandingCents),
            ],
        ];
  List<String> get _totalRow {
    if (_mode == _ReportMode.payments) {
      final paid = _payments.fold<int>(0, (sum, row) => sum + row.amountCents);
      return [
        'Total (${_payments.length} payments)',
        '',
        '',
        '',
        money(paid),
        '',
        '',
        '',
      ];
    }
    final totals = supplierPurchaseTotals(_purchases);
    return [
      'Total (${_purchases.length} purchases)',
      '',
      '',
      '',
      '',
      '',
      money(totals.total),
      money(totals.paid),
      money(totals.adjustments),
      money(totals.outstanding),
    ];
  }

  List<(String, String)> get _kpis {
    if (_mode == _ReportMode.payments) {
      return [
        ('Payments in range', '${_payments.length}'),
        (
          'Amount paid in range',
          money(_payments.fold<int>(0, (sum, row) => sum + row.amountCents)),
        ),
        (
          'Suppliers',
          '${_payments.map((row) => row.supplierId).toSet().length}',
        ),
      ];
    }
    final totals = supplierPurchaseTotals(_purchases);
    final dues = _dues;
    return [
      ('Purchase Total', money(totals.total)),
      ('Paid', money(totals.paid)),
      ('Returns / Credits', money(totals.adjustments)),
      ('Outstanding', money(totals.outstanding)),
      ('Overdue', '${dues.overdueCount} (${money(dues.overdueCents)})'),
      ('Due Today', '${dues.dueTodayCount} (${money(dues.dueTodayCents)})'),
      ('Upcoming', '${dues.upcomingCount} (${money(dues.upcomingCents)})'),
    ];
  }

  List<ReportBarItem> get _chartItems {
    if (_mode == _ReportMode.payments) return const [];
    final bySupplier = <String, int>{};
    for (final row in _purchases) {
      if (row.outstandingCents == 0) continue;
      bySupplier[row.supplierName] =
          (bySupplier[row.supplierName] ?? 0) + row.outstandingCents;
    }
    final values = bySupplier.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final max = values.isEmpty ? 1 : values.first.value;
    return [
      for (final row in values)
        ReportBarItem(
          label: row.key,
          valueLabel: money(row.value),
          fraction: row.value / max,
          color: Colors.orangeAccent,
        ),
    ];
  }

  Future<void> _exportPdf() async {
    final path = await exportReportPdf(
      filePrefix: _mode == _ReportMode.payments
          ? 'supplier_payment_history'
          : 'supplier_dues_report',
      title: _title,
      subtitle: _subtitle,
      kpis: _kpis,
      tableHeaders: _columns,
      tableRows: _rows,
      totalRow: _totalRow,
      tableNote: _tableNote,
      chartTitle: 'Outstanding Dues by Supplier',
      chartItems: _chartItems,
      pageFormat: PdfPageFormat.a4.landscape,
    );
    if (path == null || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('PDF saved: $path')));
  }

  void _applyPreset(SupplierDatePreset preset) {
    setState(() {
      _preset = preset;
      _range = supplierPresetRange(preset, BusinessDate.today());
    });
  }

  DateTimeRange? _stepped(int direction) {
    final current = _range;
    if (current == null ||
        _preset == SupplierDatePreset.all ||
        _preset == SupplierDatePreset.custom) {
      return null;
    }
    final next = stepSupplierPresetRange(_preset, current, direction);
    final today = BusinessDate.today();
    if (next.start.year < 2000 || next.start.year > today.year + 5) return null;
    if (_dateField != SupplierDateField.due || _mode == _ReportMode.payments) {
      if (next.start.isAfter(today)) return null;
    }
    return next;
  }

  void _step(int direction) {
    final next = _stepped(direction);
    if (next != null) setState(() => _range = next);
  }

  Future<void> _choosePeriodDay() async {
    final today = BusinessDate.today();
    final last =
        _mode == _ReportMode.purchases && _dateField == SupplierDateField.due
        ? DateTime.utc(today.year + 5, 12, 31)
        : today;
    final initial = _range?.start.isAfter(last) == true
        ? last
        : _range?.start ?? today;
    final selected = await showPosDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.utc(2000),
      lastDate: last,
      helpText: 'Choose a $_dateLabel date',
    );
    if (selected == null || !mounted) return;
    final preset = _preset == SupplierDatePreset.all
        ? SupplierDatePreset.today
        : _preset;
    setState(() {
      _preset = preset;
      _range = supplierPresetRange(preset, selected);
    });
  }

  Future<void> _chooseRange() async {
    final today = BusinessDate.today();
    final last =
        _mode == _ReportMode.purchases && _dateField == SupplierDateField.due
        ? DateTime.utc(today.year + 5, 12, 31)
        : today;
    final selected = await showDateRangePicker(
      context: context,
      builder: AppTheme.datePickerBuilder,
      firstDate: DateTime.utc(2000),
      lastDate: last,
      initialDateRange: _range?.end.isAfter(last) == true ? null : _range,
      helpText: 'Filter $_dateLabel',
    );
    if (selected == null || !mounted) return;
    setState(() {
      _range = selected;
      _preset = SupplierDatePreset.custom;
    });
  }

  @override
  Widget build(BuildContext context) {
    final suppliers = <String, String>{
      for (final row in _snapshot.purchases) row.supplierId: row.supplierName,
    };
    final supplierEntries = suppliers.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _title,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: _loading || _error != null ? null : _exportPdf,
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('Export PDF'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Dues & Purchases'),
                selected: _mode == _ReportMode.purchases,
                onSelected: (_) =>
                    setState(() => _mode = _ReportMode.purchases),
              ),
              ChoiceChip(
                label: const Text('Payment History'),
                selected: _mode == _ReportMode.payments,
                onSelected: (_) => setState(() => _mode = _ReportMode.payments),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final entry in const [
                (SupplierDatePreset.all, 'All dates'),
                (SupplierDatePreset.today, 'Today'),
                (SupplierDatePreset.week, 'This week'),
                (SupplierDatePreset.month, 'This month'),
                (SupplierDatePreset.year, 'This year'),
                (SupplierDatePreset.lastSeven, 'Last 7 days'),
              ])
                ChoiceChip(
                  label: Text(entry.$2),
                  selected: _preset == entry.$1,
                  onSelected: (_) => _applyPreset(entry.$1),
                ),
              OutlinedButton.icon(
                onPressed: _chooseRange,
                icon: const Icon(Icons.date_range_outlined, size: 18),
                label: const Text('Custom range'),
              ),
              if (_range != null)
                TextButton.icon(
                  onPressed: () => _applyPreset(SupplierDatePreset.all),
                  icon: const Icon(Icons.clear, size: 16),
                  label: const Text('Clear dates'),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_preset != SupplierDatePreset.all &&
                  _preset != SupplierDatePreset.custom)
                IconButton(
                  tooltip: 'Previous period',
                  onPressed: _stepped(-1) == null ? null : () => _step(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
              if (_range == null)
                const Text(
                  'All dates',
                  style: TextStyle(color: Color(0xFF99A69B)),
                )
              else ...[
                Text(
                  BusinessDate.iso(_range!.start),
                  style: const TextStyle(
                    color: Color(0xFF99A69B),
                    fontSize: 12,
                  ),
                ),
                const Icon(
                  Icons.arrow_forward_rounded,
                  size: 14,
                  color: Color(0xFF99A69B),
                ),
                Text(
                  BusinessDate.iso(_range!.end),
                  style: const TextStyle(
                    color: Color(0xFF99A69B),
                    fontSize: 12,
                  ),
                ),
              ],
              if (_preset != SupplierDatePreset.all &&
                  _preset != SupplierDatePreset.custom)
                IconButton(
                  tooltip: 'Next period',
                  onPressed: _stepped(1) == null ? null : () => _step(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              TextButton.icon(
                onPressed: _preset == SupplierDatePreset.custom
                    ? _chooseRange
                    : _choosePeriodDay,
                icon: const Icon(Icons.edit_calendar),
                label: Text(
                  _preset == SupplierDatePreset.custom
                      ? 'Edit range'
                      : 'Choose ${switch (_preset) {
                          SupplierDatePreset.week => 'week',
                          SupplierDatePreset.month => 'month',
                          SupplierDatePreset.year => 'year',
                          _ => 'day',
                        }}',
                ),
              ),
            ],
          ),
          Text(
            'Filtering by $_dateLabel',
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_mode == _ReportMode.purchases)
                DropdownButton<SupplierDateField>(
                  value: _dateField,
                  items: const [
                    DropdownMenuItem(
                      value: SupplierDateField.purchased,
                      child: Text('Filter: Purchased date'),
                    ),
                    DropdownMenuItem(
                      value: SupplierDateField.due,
                      child: Text('Filter: Due date'),
                    ),
                  ],
                  onChanged: (value) => setState(() => _dateField = value!),
                ),
              DropdownButton<String?>(
                value: _supplierId,
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('All suppliers'),
                  ),
                  for (final supplier in supplierEntries)
                    DropdownMenuItem<String?>(
                      value: supplier.key,
                      child: Text(
                        supplier.value,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() => _supplierId = value),
              ),
              DropdownButton<bool>(
                value: _newestFirst,
                items: const [
                  DropdownMenuItem(value: true, child: Text('Newest first')),
                  DropdownMenuItem(value: false, child: Text('Oldest first')),
                ],
                onChanged: (value) => setState(() => _newestFirst = value!),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.redAccent))
          else
            ReportPaperPreview(
              reportTitle: _title,
              subtitle: _subtitle,
              kpis: _kpis,
              columns: _columns,
              rows: _rows,
              totalRow: _totalRow,
              tableNote: _tableNote,
              chartTitle: 'Outstanding Dues by Supplier',
              chartItems: _chartItems,
            ),
        ],
      ),
    );
  }
}
