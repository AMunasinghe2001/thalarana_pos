import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../accounts/data/business_report.dart';
import '../../../accounts/presentation/business_date_controls.dart';
import 'report_widgets.dart';

class CashDrawerReportPage extends StatefulWidget {
  const CashDrawerReportPage({super.key});

  @override
  State<CashDrawerReportPage> createState() => CashDrawerReportPageState();
}

class CashDrawerReportPageState extends State<CashDrawerReportPage> {
  ReportPeriod _period = ReportPeriod.month;
  late ReportRange _range = ReportRange.forPeriod(
    ReportPeriod.month,
    BusinessDate.today(),
  );
  bool _loading = true;
  bool _pdfPreview = true;
  String? _error;
  List<Map<String, dynamic>> _shifts = const [];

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
      final start = '${BusinessDate.iso(_range.start)}T00:00:00+05:30';
      final end = '${BusinessDate.iso(_range.end)}T23:59:59+05:30';
      final rows = await Supabase.instance.client
          .from('cashier_shifts')
          .select()
          .gte('opened_at', start)
          .lte('opened_at', end)
          .order('opened_at', ascending: false);
      if (!mounted) return;
      setState(() {
        _shifts = (rows as List)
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

  int _cents(Object? v) => (v as num?)?.toInt() ?? 0;

  String _fmtDate(Object? v) {
    final dt = DateTime.tryParse(v?.toString() ?? '')?.toLocal();
    if (dt == null) return '-';
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _exportPdf() async {
    final totalExpected = _shifts.fold<int>(
      0,
      (s, r) => s + _cents(r['expected_cash_cents']),
    );
    final totalActual = _shifts.fold<int>(
      0,
      (s, r) => s + _cents(r['actual_cash_cents']),
    );
    final totalVariance = totalActual - totalExpected;
    final path = await exportReportPdf(
      filePrefix: 'cash_drawer_report',
      title: 'Cashier Shifts & Drawer Report',
      subtitle:
          'Period: ${BusinessDate.iso(_range.start)} to ${BusinessDate.iso(_range.end)}',
      kpis: [
        ('Total Shifts', '${_shifts.length}'),
        ('Expected Cash', money(totalExpected)),
        ('Actual Cash', money(totalActual)),
        ('Net Variance', money(totalVariance)),
      ],
      tableHeaders: const [
        'Opened',
        'Closed',
        'Opening',
        'Expected',
        'Actual',
        'Variance',
      ],
      tableRows: [
        for (final s in _shifts)
          [
            _fmtDate(s['opened_at']),
            _fmtDate(s['closed_at']),
            money(_cents(s['opening_cash_cents'])),
            money(_cents(s['expected_cash_cents'])),
            s['actual_cash_cents'] == null
                ? 'Open'
                : money(_cents(s['actual_cash_cents'])),
            s['actual_cash_cents'] == null
                ? '-'
                : money(
                    _cents(s['actual_cash_cents']) -
                        _cents(s['expected_cash_cents']),
                  ),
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
    final totalExpected = _shifts.fold<int>(
      0,
      (s, r) => s + _cents(r['expected_cash_cents']),
    );
    final totalActual = _shifts.fold<int>(
      0,
      (s, r) => s + _cents(r['actual_cash_cents']),
    );
    final closedCount = _shifts.where((s) => s['closed_at'] != null).length;
    final variance = _shifts.fold<int>(0, (s, r) {
      if (r['actual_cash_cents'] == null) return s;
      return s +
          (_cents(r['actual_cash_cents']) - _cents(r['expected_cash_cents']));
    });

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Cashier Shifts & Drawer Report',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                ),
              ),
              ReportViewToggle(
                pdfPreview: _pdfPreview,
                onChanged: (v) => setState(() => _pdfPreview = v),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: _shifts.isEmpty ? null : _exportPdf,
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
          else if (_pdfPreview)
            ReportPaperPreview(
              reportTitle: 'Cashier Shifts & Drawer Report',
              subtitle:
                  'Period: ${BusinessDate.iso(_range.start)} to ${BusinessDate.iso(_range.end)}',
              kpis: [
                ('Total Shifts', '${_shifts.length}'),
                ('Expected Cash', money(totalExpected)),
                ('Actual Cash', money(totalActual)),
                ('Net Variance', money(variance)),
              ],
              columns: const [
                'Opened',
                'Closed',
                'Opening Float',
                'Expected Cash',
                'Actual Cash',
                'Variance',
              ],
              rows: [
                for (final s in _shifts)
                  [
                    _fmtDate(s['opened_at']),
                    _fmtDate(s['closed_at']),
                    money(_cents(s['opening_cash_cents'])),
                    money(_cents(s['expected_cash_cents'])),
                    s['actual_cash_cents'] == null
                        ? 'Open'
                        : money(_cents(s['actual_cash_cents'])),
                    s['actual_cash_cents'] == null
                        ? '-'
                        : money(
                            _cents(s['actual_cash_cents']) -
                                _cents(s['expected_cash_cents']),
                          ),
                  ],
              ],
            )
          else ...[
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                ReportKpiCard(
                  label: 'Total Shifts ($closedCount closed)',
                  value: '${_shifts.length}',
                  icon: Icons.point_of_sale_outlined,
                ),
                ReportKpiCard(
                  label: 'Expected Cash',
                  value: money(totalExpected),
                  icon: Icons.calculate_outlined,
                  color: Colors.lightBlueAccent,
                ),
                ReportKpiCard(
                  label: 'Actual Cash',
                  value: money(totalActual),
                  icon: Icons.payments_outlined,
                ),
                ReportKpiCard(
                  label: 'Net Variance',
                  value: money(variance),
                  icon: Icons.balance_rounded,
                  color: variance < 0 ? Colors.redAccent : AppTheme.posGreen,
                ),
              ],
            ),
            const SizedBox(height: 18),
            ReportTableCard(
              title: 'Shift Reconciliation Table',
              columns: const [
                'Opened',
                'Closed',
                'Opening Float',
                'Expected Cash',
                'Actual Cash',
                'Variance',
              ],
              rows: [
                for (final s in _shifts)
                  [
                    _fmtDate(s['opened_at']),
                    _fmtDate(s['closed_at']),
                    money(_cents(s['opening_cash_cents'])),
                    money(_cents(s['expected_cash_cents'])),
                    s['actual_cash_cents'] == null
                        ? 'Open'
                        : money(_cents(s['actual_cash_cents'])),
                    s['actual_cash_cents'] == null
                        ? '-'
                        : money(
                            _cents(s['actual_cash_cents']) -
                                _cents(s['expected_cash_cents']),
                          ),
                  ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
