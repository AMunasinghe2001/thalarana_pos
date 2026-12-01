import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../accounts/data/business_report.dart';
import '../../data/admin_profile_repository.dart';
import 'report_widgets.dart';

class InventoryReportPage extends StatefulWidget {
  const InventoryReportPage({super.key});

  @override
  State<InventoryReportPage> createState() => InventoryReportPageState();
}

class InventoryReportPageState extends State<InventoryReportPage> {
  bool _loading = true;
  final bool _pdfPreview = true;
  String? _error;
  int _lowStockThreshold = 5;
  List<Map<String, dynamic>> _rows = const [];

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
      final res = await client.rpc('get_stock_valuation_report');
      if (!mounted) return;
      setState(() {
        _lowStockThreshold = profile.lowStockThreshold;
        _rows = (res as List)
            .map((r) => Map<String, dynamic>.from(r as Map))
            .toList(growable: false);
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

  int _cents(Object? v) => (((v as num?)?.toDouble() ?? 0) * 100).round();

  String _status(int qty) {
    if (qty <= 0) return 'Sold out';
    if (qty <= _lowStockThreshold) return 'Low stock';
    return 'In stock';
  }

  Future<void> _exportPdf() async {
    final totalCost = _rows.fold<int>(0, (s, r) => s + _cents(r['cost_value']));
    final totalRetail = _rows.fold<int>(
      0,
      (s, r) => s + _cents(r['retail_value']),
    );
    final lowCount = _rows
        .where(
          (r) =>
              ((r['stock_quantity'] as num?)?.toInt() ?? 0) <=
              _lowStockThreshold,
        )
        .length;
    final path = await exportReportPdf(
      filePrefix: 'inventory_valuation_report',
      title: 'Inventory & Stock Valuation Report',
      subtitle: 'Generated on ${BusinessDate.iso(BusinessDate.today())}',
      kpis: [
        ('Tracked Items', '${_rows.length}'),
        ('Low / Sold Out', '$lowCount'),
        ('Total Cost Value', money(totalCost)),
        ('Total Retail Value', money(totalRetail)),
      ],
      tableHeaders: const [
        'Item',
        'Stock',
        'Cost Value',
        'Retail Value',
        'Status',
      ],
      tableRows: [
        for (final r in _rows)
          [
            r['name']?.toString() ?? '-',
            '${(r['stock_quantity'] as num?)?.toInt() ?? 0}',
            money(_cents(r['cost_value'])),
            money(_cents(r['retail_value'])),
            _status((r['stock_quantity'] as num?)?.toInt() ?? 0),
          ],
      ],
      chartTitle: 'Top Stock Value Items (Retail)',
      chartItems: _stockValueChartItems(),
    );
    if (path == null) return;
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('PDF saved: $path')));
  }

  @override
  Widget build(BuildContext context) {
    final totalCost = _rows.fold<int>(0, (s, r) => s + _cents(r['cost_value']));
    final totalRetail = _rows.fold<int>(
      0,
      (s, r) => s + _cents(r['retail_value']),
    );
    final lowCount = _rows
        .where(
          (r) =>
              ((r['stock_quantity'] as num?)?.toInt() ?? 0) <=
              _lowStockThreshold,
        )
        .length;

    final sortedByRetail = [..._rows]
      ..sort(
        (a, b) =>
            _cents(b['retail_value']).compareTo(_cents(a['retail_value'])),
      );
    final topItems = sortedByRetail.take(6).toList(growable: false);
    final maxRetail = topItems.isEmpty
        ? 1
        : _cents(topItems.first['retail_value']);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Inventory & Stock Valuation Report',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                ),
              ),
              FilledButton.icon(
                onPressed: _rows.isEmpty ? null : _exportPdf,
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
              reportTitle: 'Inventory & Stock Valuation Report',
              subtitle:
                  'Generated on ${BusinessDate.iso(BusinessDate.today())}',
              kpis: [
                ('Tracked Items', '${_rows.length}'),
                ('Low / Sold Out', '$lowCount'),
                ('Total Cost Value', money(totalCost)),
                ('Total Retail Value', money(totalRetail)),
              ],
              columns: const [
                'Item',
                'Stock Qty',
                'Cost Value',
                'Retail Value',
                'Status',
              ],
              rows: [
                for (final r in _rows)
                  [
                    r['name']?.toString() ?? '-',
                    '${(r['stock_quantity'] as num?)?.toInt() ?? 0}',
                    money(_cents(r['cost_value'])),
                    money(_cents(r['retail_value'])),
                    _status((r['stock_quantity'] as num?)?.toInt() ?? 0),
                  ],
              ],
              chartTitle: 'Top Stock Value Items (Retail)',
              chartItems: [
                for (final r in topItems)
                  ReportBarItem(
                    label:
                        '${r['name']} (${(r['stock_quantity'] as num?)?.toInt() ?? 0})',
                    valueLabel: money(_cents(r['retail_value'])),
                    fraction: maxRetail == 0
                        ? 0
                        : _cents(r['retail_value']) / maxRetail,
                  ),
              ],
            )
          else ...[
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                ReportKpiCard(
                  label: 'Tracked Items',
                  value: '${_rows.length}',
                  icon: Icons.inventory_2_outlined,
                ),
                ReportKpiCard(
                  label: 'Low / Sold Out (≤ $_lowStockThreshold)',
                  value: '$lowCount',
                  icon: Icons.warning_amber_rounded,
                  color: lowCount > 0
                      ? Colors.orangeAccent
                      : Colors.lightBlueAccent,
                ),
                ReportKpiCard(
                  label: 'Total Cost Value',
                  value: money(totalCost),
                  icon: Icons.attach_money,
                  color: Colors.lightBlueAccent,
                ),
                ReportKpiCard(
                  label: 'Total Retail Value',
                  value: money(totalRetail),
                  icon: Icons.storefront_outlined,
                ),
              ],
            ),
            const SizedBox(height: 18),
            ReportBarChartCard(
              title: 'Top Stock Value Items (Retail)',
              subtitle:
                  'Highest retail stock valuation items currently in inventory',
              items: [
                for (final r in topItems)
                  ReportBarItem(
                    label:
                        '${r['name']} (${(r['stock_quantity'] as num?)?.toInt() ?? 0})',
                    valueLabel: money(_cents(r['retail_value'])),
                    fraction: maxRetail == 0
                        ? 0
                        : _cents(r['retail_value']) / maxRetail,
                  ),
              ],
            ),
            const SizedBox(height: 18),
            ReportTableCard(
              title: 'Stock Valuation Table',
              columns: const [
                'Item',
                'Stock Qty',
                'Cost Value',
                'Retail Value',
                'Status',
              ],
              rows: [
                for (final r in _rows)
                  [
                    r['name']?.toString() ?? '-',
                    '${(r['stock_quantity'] as num?)?.toInt() ?? 0}',
                    money(_cents(r['cost_value'])),
                    money(_cents(r['retail_value'])),
                    _status((r['stock_quantity'] as num?)?.toInt() ?? 0),
                  ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  List<ReportBarItem> _stockValueChartItems() {
    final values = [..._rows]
      ..sort(
        (a, b) =>
            _cents(b['retail_value']).compareTo(_cents(a['retail_value'])),
      );
    final top = values.take(6).toList();
    final maximum = top.isEmpty ? 1 : _cents(top.first['retail_value']);
    return [
      for (final row in top)
        ReportBarItem(
          label:
              '${row['name']} (${(row['stock_quantity'] as num?)?.toInt() ?? 0})',
          valueLabel: money(_cents(row['retail_value'])),
          fraction: _cents(row['retail_value']) / maximum,
        ),
    ];
  }
}
