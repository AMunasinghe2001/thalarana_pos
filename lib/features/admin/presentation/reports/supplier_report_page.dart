import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/data/app_data_sync.dart';
import '../../../../core/widgets/pos_select_field.dart';
import '../../../accounts/data/business_report.dart';
import '../../../accounts/presentation/business_date_controls.dart';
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
  static const _allSuppliersValue = '__all_suppliers__';
  bool _loading = true;
  bool _hasLoaded = false;
  String? _error;
  int _creditDays = kSupplierPaymentCreditDays;
  SupplierReportSnapshot _snapshot = const SupplierReportSnapshot([], []);
  _ReportMode _mode = _ReportMode.purchases;
  SupplierDatePreset _preset = SupplierDatePreset.today;
  DateTimeRange? _range = DateTimeRange(
    start: BusinessDate.today(),
    end: BusinessDate.today(),
  );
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
      _loading = !_hasLoaded;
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
        _hasLoaded = true;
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
          AdminDateFilterBar(
            preset: switch (_preset) {
              SupplierDatePreset.all => AdminDatePreset.all,
              SupplierDatePreset.today => AdminDatePreset.day,
              SupplierDatePreset.lastSeven => AdminDatePreset.lastSeven,
              SupplierDatePreset.week => AdminDatePreset.week,
              SupplierDatePreset.month => AdminDatePreset.month,
              SupplierDatePreset.year => AdminDatePreset.year,
              SupplierDatePreset.custom => AdminDatePreset.custom,
            },
            range: _range,
            showAllDates: true,
            showLastSeven: true,
            dateFieldLabel: _dateLabel,
            lastDate:
                _mode == _ReportMode.purchases &&
                    _dateField == SupplierDateField.due
                ? DateTime.utc(BusinessDate.today().year + 5, 12, 31)
                : BusinessDate.today(),
            onChanged: (preset, range) {
              setState(() {
                _preset = switch (preset) {
                  AdminDatePreset.all => SupplierDatePreset.all,
                  AdminDatePreset.day => SupplierDatePreset.today,
                  AdminDatePreset.lastSeven => SupplierDatePreset.lastSeven,
                  AdminDatePreset.week => SupplierDatePreset.week,
                  AdminDatePreset.month => SupplierDatePreset.month,
                  AdminDatePreset.year => SupplierDatePreset.year,
                  AdminDatePreset.custom => SupplierDatePreset.custom,
                };
                _range = range;
              });
            },
          ),
          const SizedBox(height: 8),
          Text(
            'Filtering by $_dateLabel',
            style: TextStyle(
              color: Theme.of(
                context,
              ).colorScheme.onSurface.withValues(alpha: .72),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_mode == _ReportMode.purchases)
                SizedBox(
                  width: 220,
                  child: PosSelectField<SupplierDateField>(
                    label: 'Date filter',
                    value: _dateField,
                    options: const [
                      PosSelectOption(
                        SupplierDateField.purchased,
                        'Purchased date',
                        Icons.calendar_today_outlined,
                      ),
                      PosSelectOption(
                        SupplierDateField.due,
                        'Due date',
                        Icons.event_available_outlined,
                      ),
                    ],
                    onChanged: (value) => setState(() => _dateField = value),
                  ),
                ),
              SizedBox(
                width: 230,
                child: PosSelectField<String>(
                  label: 'Supplier',
                  value: _supplierId ?? _allSuppliersValue,
                  options: [
                    const PosSelectOption(
                      _allSuppliersValue,
                      'All suppliers',
                      Icons.groups_outlined,
                    ),
                    for (final supplier in supplierEntries)
                      PosSelectOption(
                        supplier.key,
                        supplier.value,
                        Icons.storefront_outlined,
                      ),
                  ],
                  onChanged: (value) => setState(
                    () => _supplierId = value == _allSuppliersValue
                        ? null
                        : value,
                  ),
                ),
              ),
              SizedBox(
                width: 180,
                child: PosSelectField<bool>(
                  label: 'Sort order',
                  value: _newestFirst,
                  options: const [
                    PosSelectOption(
                      true,
                      'Newest first',
                      Icons.arrow_downward_rounded,
                    ),
                    PosSelectOption(
                      false,
                      'Oldest first',
                      Icons.arrow_upward_rounded,
                    ),
                  ],
                  onChanged: (value) => setState(() => _newestFirst = value),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading && !_hasLoaded)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_error != null && !_hasLoaded)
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
