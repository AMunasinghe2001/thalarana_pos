import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../accounts/data/business_report.dart';
import '../../data/admin_profile_repository.dart';
import '../supplier_due_alerts_panel.dart';
import 'report_widgets.dart';

class SupplierReportPage extends StatefulWidget {
  const SupplierReportPage({super.key});

  @override
  State<SupplierReportPage> createState() => SupplierReportPageState();
}

class SupplierReportPageState extends State<SupplierReportPage> {
  bool _loading = true;
  final bool _pdfPreview = true;
  String? _error;
  SupplierDueSummary _summary = SupplierDueSummary.empty;
  int _creditDays = kSupplierPaymentCreditDays;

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
      final client = Supabase.instance.client;
      final profile = await AdminProfileRepository(client).fetchProfile();
      final summary = await fetchSupplierDueSummary(
        client: client,
        creditDays: profile.supplierCreditDays,
      );
      if (!mounted) return;
      setState(() {
        _creditDays = profile.supplierCreditDays;
        _summary = summary;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _exportPdf() async {
    final path = await exportReportPdf(
      filePrefix: 'supplier_dues_report',
      title: 'Supplier Dues & Purchases Report',
      subtitle:
          '$_creditDays-day payment terms · Generated on ${BusinessDate.iso(BusinessDate.today())}',
      kpis: [
        ('Total Unpaid Dues', money(_summary.totalDueCents)),
        (
          'Overdue',
          '${_summary.overdueCount} (${money(_summary.overdueCents)})',
        ),
        (
          'Due Today',
          '${_summary.dueTodayCount} (${money(_summary.dueTodayCents)})',
        ),
        (
          'Upcoming',
          '${_summary.upcomingCount} (${money(_summary.upcomingCents)})',
        ),
      ],
      tableHeaders: const [
        'Supplier',
        'Purchase #',
        'Purchased',
        'Due Date',
        'Status',
        'Outstanding',
      ],
      tableRows: [
        for (final a in _summary.alerts)
          [
            a.supplierName,
            '#${a.purchaseNumber}',
            BusinessDate.iso(a.purchaseDate),
            BusinessDate.iso(a.dueDate),
            a.dueStatusLabel,
            money(a.outstandingCents),
          ],
      ],
      chartTitle: 'Outstanding Dues by Supplier',
      chartItems: _supplierChartItems(),
    );
    if (path == null) return;
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('PDF saved: $path')));
  }

  @override
  Widget build(BuildContext context) {
    final bySupplier = <String, int>{};
    for (final a in _summary.alerts) {
      bySupplier[a.supplierName] =
          (bySupplier[a.supplierName] ?? 0) + a.outstandingCents;
    }
    final supplierEntries = bySupplier.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final maxDue = supplierEntries.isEmpty ? 1 : supplierEntries.first.value;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Supplier Dues & Purchases Report',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                ),
              ),
              FilledButton.icon(
                onPressed: _summary.alerts.isEmpty ? null : _exportPdf,
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('Export PDF'),
              ),
            ],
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
          else if (_pdfPreview)
            ReportPaperPreview(
              reportTitle: 'Supplier Dues & Purchases Report',
              subtitle:
                  '$_creditDays-day payment terms · Generated on ${BusinessDate.iso(BusinessDate.today())}',
              kpis: [
                ('Total Unpaid Dues', money(_summary.totalDueCents)),
                (
                  'Overdue',
                  '${_summary.overdueCount} (${money(_summary.overdueCents)})',
                ),
                (
                  'Due Today',
                  '${_summary.dueTodayCount} (${money(_summary.dueTodayCents)})',
                ),
                (
                  'Upcoming',
                  '${_summary.upcomingCount} (${money(_summary.upcomingCents)})',
                ),
              ],
              columns: const [
                'Supplier',
                'Purchase #',
                'Invoice',
                'Purchased',
                'Due Date',
                'Status',
                'Outstanding',
              ],
              rows: [
                for (final a in _summary.alerts)
                  [
                    a.supplierName,
                    '#${a.purchaseNumber}',
                    a.supplierInvoice.isEmpty ? '-' : a.supplierInvoice,
                    BusinessDate.iso(a.purchaseDate),
                    BusinessDate.iso(a.dueDate),
                    a.dueStatusLabel,
                    money(a.outstandingCents),
                  ],
              ],
              chartTitle: 'Outstanding Dues by Supplier',
              chartItems: _supplierChartItems(),
            )
          else ...[
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                ReportKpiCard(
                  label: 'Total Unpaid Dues',
                  value: money(_summary.totalDueCents),
                  icon: Icons.storefront_outlined,
                ),
                ReportKpiCard(
                  label: 'Overdue (${_summary.overdueCount})',
                  value: money(_summary.overdueCents),
                  icon: Icons.error_outline,
                  color: Colors.redAccent,
                ),
                ReportKpiCard(
                  label: 'Due Today (${_summary.dueTodayCount})',
                  value: money(_summary.dueTodayCents),
                  icon: Icons.notification_important_outlined,
                  color: Colors.orangeAccent,
                ),
                ReportKpiCard(
                  label: 'Upcoming (${_summary.upcomingCount})',
                  value: money(_summary.upcomingCents),
                  icon: Icons.schedule_rounded,
                  color: Colors.lightBlueAccent,
                ),
              ],
            ),
            const SizedBox(height: 18),
            ReportBarChartCard(
              title: 'Outstanding Dues by Supplier',
              subtitle: 'Suppliers ranked by total unpaid balance',
              items: [
                for (final entry in supplierEntries)
                  ReportBarItem(
                    label: entry.key,
                    valueLabel: money(entry.value),
                    fraction: maxDue == 0 ? 0 : entry.value / maxDue,
                    color: Colors.orangeAccent,
                  ),
              ],
            ),
            const SizedBox(height: 18),
            ReportTableCard(
              title: 'Unpaid & Due Invoices ($_creditDays-day terms)',
              columns: const [
                'Supplier',
                'Purchase #',
                'Invoice',
                'Purchased',
                'Due Date',
                'Status',
                'Outstanding',
              ],
              rows: [
                for (final a in _summary.alerts)
                  [
                    a.supplierName,
                    '#${a.purchaseNumber}',
                    a.supplierInvoice.isEmpty ? '-' : a.supplierInvoice,
                    BusinessDate.iso(a.purchaseDate),
                    BusinessDate.iso(a.dueDate),
                    a.dueStatusLabel,
                    money(a.outstandingCents),
                  ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  List<ReportBarItem> _supplierChartItems() {
    final bySupplier = <String, int>{};
    for (final alert in _summary.alerts) {
      bySupplier[alert.supplierName] =
          (bySupplier[alert.supplierName] ?? 0) + alert.outstandingCents;
    }
    final values = bySupplier.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final maximum = values.isEmpty ? 1 : values.first.value;
    return [
      for (final entry in values)
        ReportBarItem(
          label: entry.key,
          valueLabel: money(entry.value),
          fraction: entry.value / maximum,
          color: Colors.orangeAccent,
        ),
    ];
  }
}
