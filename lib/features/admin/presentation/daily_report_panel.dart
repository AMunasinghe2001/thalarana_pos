import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../accounts/data/business_report.dart';
import 'admin_dashboard.dart';
import 'reports/report_widgets.dart';

/// Snapshot of realized gross profit for a single business day.
class DailyProfitSummary {
  const DailyProfitSummary({
    required this.knownCostCents,
    required this.unknownLines,
    required this.realizedProfitCents,
    this.available = true,
  });

  static const unavailable = DailyProfitSummary(
    knownCostCents: 0,
    unknownLines: 0,
    realizedProfitCents: null,
    available: false,
  );

  final int knownCostCents;
  final int unknownLines;
  final int? realizedProfitCents;
  final bool available;

  factory DailyProfitSummary.fromJson(Map<String, dynamic> row) {
    int toCents(Object? v) => (((v as num?)?.toDouble() ?? 0) * 100).round();
    final profitRaw = row['realized_profit'];
    return DailyProfitSummary(
      knownCostCents: toCents(row['known_cost']),
      unknownLines: (row['unknown_lines'] as num?)?.toInt() ?? 0,
      realizedProfitCents: profitRaw == null ? null : toCents(profitRaw),
      available: true,
    );
  }
}

/// A single supplier payment recorded on the selected business day.
class DailySupplierPayment {
  const DailySupplierPayment({
    required this.supplierName,
    required this.purchaseNumber,
    required this.invoice,
    required this.method,
    required this.amountCents,
    this.note = '',
  });

  final String supplierName;
  final int purchaseNumber;
  final String invoice;
  final String method;
  final int amountCents;
  final String note;
}

/// A voided / returned customer bill recorded on the selected business day.
class DailyVoidedOrder {
  const DailyVoidedOrder({
    required this.amountCents,
    required this.method,
    required this.reason,
  });

  final int amountCents;
  final String method;
  final String reason;
}

/// A supplier stock return recorded on the selected business day.
class DailySupplierReturn {
  const DailySupplierReturn({
    required this.supplierName,
    required this.returnNumber,
    required this.amountCents,
    this.note = '',
  });

  final String supplierName;
  final int returnNumber;
  final int amountCents;
  final String note;
}

/// Single-day supplementary operational snapshot (supplier payments, returns, voids, cash drawer).
class DailyExtrasSummary {
  const DailyExtrasSummary({
    this.profit = DailyProfitSummary.unavailable,
    this.supplierPayments = const [],
    this.supplierReturns = const [],
    this.voidedOrders = const [],
    this.voidCount = 0,
    this.shiftCount = 0,
    this.openShiftCount = 0,
    this.openingCashCents = 0,
    this.expectedCashCents = 0,
    this.actualCashCents,
  });

  static const empty = DailyExtrasSummary();

  final DailyProfitSummary profit;
  final List<DailySupplierPayment> supplierPayments;
  final List<DailySupplierReturn> supplierReturns;
  final List<DailyVoidedOrder> voidedOrders;
  final int voidCount;
  final int shiftCount;
  final int openShiftCount;
  int get closedShiftCount => shiftCount - openShiftCount;
  final int openingCashCents;
  final int expectedCashCents;
  final int? actualCashCents;

  int get supplierPaymentsTotalCents =>
      supplierPayments.fold(0, (sum, p) => sum + p.amountCents);
  int get supplierReturnsTotalCents =>
      supplierReturns.fold(0, (sum, r) => sum + r.amountCents);
}

/// The PDF and the screen use the same report snapshot. Keep each table's
/// source explicit so supplier payments are not added to expenses twice.
class DailyPdfSection {
  const DailyPdfSection(this.title, this.headers, this.rows, {this.total});

  final String title;
  final List<String> headers;
  final List<List<String>> rows;
  final List<String>? total;
}

String dailyReportLabel(String key) => switch (key) {
  'cash' => 'Cash',
  'card' => 'Card',
  'transfer' || 'bank_transfer' => 'Bank transfer',
  'takeaway' => 'Takeaway',
  'dining' => 'Dining',
  'party' => 'Party',
  _ => key.trim().isEmpty ? 'Other' : key,
};

List<DailyPdfSection> dailyReportPdfSections(
  BusinessReport report,
  DailyExtrasSummary extras,
  List<ProductSales> products,
) {
  final incomeEntries = report.entries.where(
    (e) => e.type == 'income' && !e.voided,
  );
  final expenseEntries = report.entries.where(
    (e) => e.type == 'expense' && !e.voided,
  );
  return [
    DailyPdfSection(
      'By payment method',
      const ['Method', 'Orders', 'Amount'],
      [
        for (final p in report.payments)
          [dailyReportLabel(p.label), '${p.count}', money(p.amountCents)],
      ],
      total: ['Total net sales', '${report.orderCount}', money(report.sales)],
    ),
    DailyPdfSection(
      'By service type',
      const ['Service', 'Orders', 'Amount'],
      [
        for (final s in report.orderTypes)
          [dailyReportLabel(s.label), '${s.count}', money(s.amountCents)],
      ],
      total: ['Total net sales', '${report.orderCount}', money(report.sales)],
    ),
    DailyPdfSection(
      'Other income entries',
      const ['Description', 'Note', 'Amount'],
      [
        for (final e in incomeEntries)
          [e.category, e.note.isEmpty ? '-' : e.note, money(e.amountCents)],
      ],
      total: ['Total other income', '', money(report.income)],
    ),
    DailyPdfSection(
      'Expenses by category',
      const ['Category', 'Entries', 'Amount'],
      [
        for (final e in report.expenses)
          [e.label, '${e.count}', money(e.amountCents)],
      ],
      total: [
        'Total expenses',
        '${report.expenses.fold<int>(0, (sum, e) => sum + e.count)}',
        money(report.expense),
      ],
    ),
    DailyPdfSection(
      'Supplier payments included in expenses',
      const ['Supplier', 'Purchase', 'Invoice', 'Method / Note', 'Amount'],
      [
        for (final p in extras.supplierPayments)
          [
            p.supplierName,
            '#${p.purchaseNumber}',
            p.invoice.isEmpty ? '-' : p.invoice,
            '${dailyReportLabel(p.method)}${p.note.isEmpty ? '' : ' / ${p.note}'}',
            money(p.amountCents),
          ],
      ],
      total: [
        'Total supplier payments',
        '',
        '',
        '',
        money(extras.supplierPaymentsTotalCents),
      ],
    ),
    DailyPdfSection(
      'Itemized payouts and expenses',
      const ['Category / Reason', 'Note', 'Amount'],
      [
        for (final e in expenseEntries)
          [e.category, e.note.isEmpty ? '-' : e.note, money(e.amountCents)],
      ],
      total: ['Total expenses', '', money(report.expense)],
    ),
    DailyPdfSection(
      'Day operations and cash drawer',
      const ['Metric', 'Value'],
      [
        ['Voided orders', '${extras.voidCount}'],
        ['Discounts given', money(report.discount)],
        [
          'Cashier shifts',
          extras.shiftCount == 0 ? 'No shift' : '${extras.shiftCount} shift(s)',
        ],
        if (extras.shiftCount > 0) ...[
          [
            'Shift status',
            '${extras.closedShiftCount} closed / ${extras.openShiftCount} open',
          ],
          ['Opening float', money(extras.openingCashCents)],
          ['Expected cash', money(extras.expectedCashCents)],
          [
            'Actual cash (closed shifts)',
            extras.actualCashCents == null
                ? 'Shift open'
                : money(extras.actualCashCents!),
          ],
        ],
      ],
    ),
    DailyPdfSection(
      'Supplier stock returns',
      const ['Supplier', 'Return', 'Note', 'Amount'],
      [
        for (final r in extras.supplierReturns)
          [
            r.supplierName,
            '#${r.returnNumber}',
            r.note.isEmpty ? '-' : r.note,
            money(r.amountCents),
          ],
      ],
      total: ['Total returns', '', '', money(extras.supplierReturnsTotalCents)],
    ),
    DailyPdfSection(
      'Voided / returned bills',
      const ['Payment', 'Reason', 'Voided amount'],
      [
        for (final v in extras.voidedOrders)
          [dailyReportLabel(v.method), v.reason, money(v.amountCents)],
      ],
      total: [
        'Total voided bills',
        '${extras.voidCount}',
        money(
          extras.voidedOrders.fold<int>(0, (sum, v) => sum + v.amountCents),
        ),
      ],
    ),
    DailyPdfSection(
      'Items sold on this day',
      const ['Item', 'Quantity sold', 'Revenue'],
      [
        for (final p in products)
          [p.name, '${p.quantity}', money(p.amountCents)],
      ],
      total: [
        'Shown items total',
        '${products.fold<int>(0, (sum, p) => sum + p.quantity)}',
        money(products.fold<int>(0, (sum, p) => sum + p.amountCents)),
      ],
    ),
  ];
}

Future<Uint8List> buildDailyReportPdf({
  required DateTime date,
  required BusinessReport report,
  required DailyExtrasSummary extras,
  required List<ProductSales> products,
  required ReportPresentationSettings settings,
  pw.MemoryImage? logo,
}) async {
  final sections = dailyReportPdfSections(report, extras, products);
  final profit = extras.profit;
  final profitText = profit.realizedProfitCents == null
      ? 'N/A'
      : money(profit.realizedProfitCents!);
  final profitNote = !profit.available
      ? 'Cost snapshot unavailable'
      : profit.unknownLines > 0
      ? '${profit.unknownLines} line(s) missing cost; known cost ${money(profit.knownCostCents)}'
      : 'Known cost ${money(profit.knownCostCents)}';
  final green = PdfColor.fromHex('#087C55');
  final blue = PdfColor.fromHex('#1276A8');
  final orange = PdfColor.fromHex('#AD5B21');
  final ink = PdfColor.fromHex('#1D2C27');
  final line = PdfColor.fromHex('#CFDAD3');
  final pdf = pw.Document();
  pw.Widget sectionBar(String title, PdfColor color) => pw.Container(
    width: double.infinity,
    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: pw.BoxDecoration(
      color: color,
      borderRadius: pw.BorderRadius.circular(4),
    ),
    child: pw.Text(
      title,
      style: pw.TextStyle(
        color: PdfColors.white,
        fontSize: 11,
        fontWeight: pw.FontWeight.bold,
      ),
    ),
  );
  pw.Widget table(DailyPdfSection section) {
    final rows = section.rows.isEmpty
        ? [
            List<String>.generate(
              section.headers.length,
              (i) => i == 0 ? 'None recorded' : '',
            ),
          ]
        : section.rows;
    return pw.Table.fromTextArray(
      headers: section.headers,
      data: [...rows, if (section.total != null) section.total!],
      headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#E8EEE9')),
      headerStyle: pw.TextStyle(
        fontSize: 8,
        fontWeight: pw.FontWeight.bold,
        color: ink,
      ),
      cellStyle: pw.TextStyle(fontSize: 8, color: ink),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      border: pw.TableBorder.all(color: line, width: 0.5),
      rowDecoration: pw.BoxDecoration(color: reportPdfRowColor(0)),
      oddRowDecoration: pw.BoxDecoration(color: reportPdfRowColor(1)),
      cellDecoration: (index, cell, row) =>
          section.total != null && row == rows.length + 1
          ? pw.BoxDecoration(color: PdfColor.fromHex('#DDEBE2'))
          : const pw.BoxDecoration(),
    );
  }

  final kpis = <(String, String)>[
    ('Net sales', money(report.sales)),
    ('Other income', money(report.income)),
    ('Total inflows', money(report.sales + report.income)),
    ('Expenses / paid out', money(report.expense)),
    ('Supplier payments', money(extras.supplierPaymentsTotalCents)),
    ('Realized gross profit', profitText),
    ('Net balance', money(report.net)),
  ];
  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      maxPages: 100,
      margin: const pw.EdgeInsets.all(38),
      footer: (context) => pw.Container(
        padding: const pw.EdgeInsets.only(top: 7),
        decoration: pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: line)),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'Daily business report  |  ${BusinessDate.iso(date)}',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
            ),
            pw.Text(
              'Page ${context.pageNumber} of ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
            ),
          ],
        ),
      ),
      build: (context) => [
        pw.Row(
          children: [
            if (logo != null && settings.showLogo) ...[
              reportPdfLogoBadge(logo),
              pw.SizedBox(width: 12),
            ],
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    settings.displayTitle,
                    style: pw.TextStyle(
                      fontSize: 17,
                      fontWeight: pw.FontWeight.bold,
                      color: ink,
                    ),
                  ),
                  if (settings.headerSubtitle.trim().isNotEmpty)
                    pw.Text(
                      settings.headerSubtitle.trim(),
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  pw.Text(
                    'DAILY BUSINESS REPORT',
                    style: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                      color: green,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(9),
          decoration: pw.BoxDecoration(
            color: PdfColor.fromHex('#ECF3EE'),
            border: pw.Border.all(color: line),
            borderRadius: pw.BorderRadius.circular(4),
          ),
          child: pw.Text(
            'Business date: ${BusinessDate.iso(date)}   |   Voided orders: ${extras.voidCount}   |   Discounts: ${money(report.discount)}',
            style: pw.TextStyle(fontSize: 9, color: ink),
          ),
        ),
        pw.SizedBox(height: 12),
        sectionBar('KPI SUMMARY', green),
        pw.SizedBox(height: 7),
        pw.Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final k in kpis)
              pw.Container(
                width: 116,
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: line),
                  borderRadius: pw.BorderRadius.circular(5),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      k.$1,
                      style: const pw.TextStyle(
                        fontSize: 7,
                        color: PdfColors.grey700,
                      ),
                    ),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      k.$2,
                      style: pw.TextStyle(
                        fontSize: 10,
                        fontWeight: pw.FontWeight.bold,
                        color: k.$1 == 'Net balance' && report.net < 0
                            ? PdfColors.red700
                            : ink,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        pw.SizedBox(height: 5),
        pw.Text(
          'Realized gross profit: $profitNote. Supplier payments are included in expenses; net balance is not gross profit.',
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
        ),
        pw.SizedBox(height: 14),
        sectionBar('WHAT CAME IN', green),
        for (final s in sections.take(3)) ...[
          pw.SizedBox(height: 9),
          pw.Text(
            s.title,
            style: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: green,
            ),
          ),
          pw.SizedBox(height: 4),
          table(s),
        ],
        pw.SizedBox(height: 14),
        sectionBar('WHAT WAS PAID OUT', orange),
        for (final s in sections.skip(3).take(3)) ...[
          pw.SizedBox(height: 9),
          pw.Text(
            s.title,
            style: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: orange,
            ),
          ),
          pw.SizedBox(height: 4),
          table(s),
        ],
        pw.SizedBox(height: 14),
        sectionBar('DAY OPERATIONS & CASH DRAWER', blue),
        pw.SizedBox(height: 5),
        table(sections[6]),
        pw.SizedBox(height: 14),
        sectionBar('RETURNS & VOIDS', orange),
        for (final s in sections.skip(7).take(2)) ...[
          pw.SizedBox(height: 9),
          pw.Text(
            s.title,
            style: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: orange,
            ),
          ),
          pw.SizedBox(height: 4),
          table(s),
        ],
        pw.SizedBox(height: 14),
        sectionBar('ITEMS SOLD ON THIS DAY', green),
        pw.SizedBox(height: 5),
        table(sections[9]),
        if (settings.footerNote.trim().isNotEmpty) ...[
          pw.SizedBox(height: 12),
          pw.Text(
            settings.footerNote.trim(),
            style: const pw.TextStyle(fontSize: 8),
          ),
        ],
      ],
    ),
  );
  return pdf.save();
}

/// Dedicated single-day owner/operator report: what came in, what was paid out,
/// supplier payments, cash drawer snapshot, and realized profit vs net balance.
class DailyReportPanel extends StatefulWidget {
  const DailyReportPanel({
    super.key,
    required this.date,
    required this.report,
    this.topProducts = const [],
    this.extrasSummary,
    this.extrasLoader,
  });

  final DateTime date;
  final BusinessReport report;
  final List<ProductSales> topProducts;
  final DailyExtrasSummary? extrasSummary;
  final Future<DailyExtrasSummary> Function(DateTime date)? extrasLoader;

  @override
  State<DailyReportPanel> createState() => _DailyReportPanelState();
}

class _DailyReportPanelState extends State<DailyReportPanel> {
  late Future<DailyExtrasSummary> _extrasFuture;

  @override
  void initState() {
    super.initState();
    _extrasFuture = _loadExtras();
  }

  @override
  void didUpdateWidget(covariant DailyReportPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.date != widget.date ||
        oldWidget.extrasSummary != widget.extrasSummary ||
        oldWidget.report != widget.report) {
      _extrasFuture = _loadExtras();
    }
  }

  Future<DailyExtrasSummary> _loadExtras() async {
    if (widget.extrasSummary != null) return widget.extrasSummary!;
    if (widget.extrasLoader != null) {
      return await widget.extrasLoader!(widget.date);
    }

    final dayIso = BusinessDate.iso(widget.date);
    final startTs = '$dayIso 00:00:00+05:30';
    final endTs = '$dayIso 23:59:59+05:30';
    final client = Supabase.instance.client;

    final profitFuture = _safe(() async {
      final res = await client.rpc(
        'get_realized_profit_report',
        params: {'p_start': dayIso, 'p_end': dayIso},
      );
      if (res is List && res.isNotEmpty) {
        return DailyProfitSummary.fromJson(
          Map<String, dynamic>.from(res.first as Map),
        );
      }
      return DailyProfitSummary.unavailable;
    }, DailyProfitSummary.unavailable);

    final supplierPaymentsFuture = _safe(() async {
      final rows = await client
          .from('supplier_payments')
          .select(
            'amount,payment_method,note,purchase:supplier_purchases(purchase_number,supplier_invoice,supplier:suppliers(name))',
          )
          .eq('payment_date', dayIso)
          .order('created_at', ascending: false);
      return (rows as List)
          .map((raw) {
            final r = Map<String, dynamic>.from(raw as Map);
            final purchase = r['purchase'] as Map?;
            final supplier = purchase?['supplier'] as Map?;
            return DailySupplierPayment(
              supplierName: supplier?['name']?.toString() ?? 'Supplier',
              purchaseNumber:
                  (purchase?['purchase_number'] as num?)?.toInt() ?? 0,
              invoice: purchase?['supplier_invoice']?.toString().trim() ?? '',
              method: r['payment_method']?.toString() ?? 'cash',
              amountCents: (((r['amount'] as num?)?.toDouble() ?? 0) * 100)
                  .round(),
              note: r['note']?.toString().trim() ?? '',
            );
          })
          .toList(growable: false);
    }, const <DailySupplierPayment>[]);

    final voidsFuture = _safe(() async {
      final rows = await client
          .from('order_voids')
          .select('reason,receipt_snapshot')
          .gte('voided_at', startTs)
          .lte('voided_at', endTs)
          .order('voided_at', ascending: false);
      return (rows as List)
          .map((raw) {
            final r = Map<String, dynamic>.from(raw as Map);
            final snap = r['receipt_snapshot'] as Map?;
            return DailyVoidedOrder(
              amountCents:
                  (((snap?['total_amount'] as num?)?.toDouble() ?? 0) * 100)
                      .round(),
              method: snap?['payment_method']?.toString() ?? 'cash',
              reason: r['reason']?.toString().trim() ?? 'Voided',
            );
          })
          .toList(growable: false);
    }, const <DailyVoidedOrder>[]);

    final supplierReturnsFuture = _safe(() async {
      final rows = await client
          .from('supplier_returns')
          .select('return_number,total_amount,note,supplier:suppliers(name)')
          .eq('return_date', dayIso)
          .order('created_at', ascending: false);
      return (rows as List)
          .map((raw) {
            final r = Map<String, dynamic>.from(raw as Map);
            final supplier = r['supplier'] as Map?;
            return DailySupplierReturn(
              supplierName: supplier?['name']?.toString() ?? 'Supplier',
              returnNumber: (r['return_number'] as num?)?.toInt() ?? 0,
              amountCents:
                  (((r['total_amount'] as num?)?.toDouble() ?? 0) * 100)
                      .round(),
              note: r['note']?.toString().trim() ?? '',
            );
          })
          .toList(growable: false);
    }, const <DailySupplierReturn>[]);

    final shiftsFuture = _safe(() async {
      final rows = await client
          .from('cashier_shifts')
          .select('opening_cash_cents,expected_cash_cents,actual_cash_cents')
          .gte('opened_at', startTs)
          .lte('opened_at', endTs);
      return (rows as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList(growable: false);
    }, const <Map<String, dynamic>>[]);

    final results = await Future.wait([
      profitFuture,
      supplierPaymentsFuture,
      voidsFuture,
      shiftsFuture,
      supplierReturnsFuture,
    ]);

    final voidedOrders = results[2] as List<DailyVoidedOrder>;
    final shifts = results[3] as List<Map<String, dynamic>>;
    final supplierReturns = results[4] as List<DailySupplierReturn>;
    final openingCash = shifts.fold<int>(
      0,
      (s, r) => s + ((r['opening_cash_cents'] as num?)?.toInt() ?? 0),
    );
    final expectedCash = shifts.fold<int>(
      0,
      (s, r) => s + ((r['expected_cash_cents'] as num?)?.toInt() ?? 0),
    );
    final closedShifts = shifts.where((r) => r['actual_cash_cents'] != null);
    final actualCash = closedShifts.isEmpty
        ? null
        : closedShifts.fold<int>(
            0,
            (s, r) => s + ((r['actual_cash_cents'] as num?)?.toInt() ?? 0),
          );

    return DailyExtrasSummary(
      profit: results[0] as DailyProfitSummary,
      supplierPayments: results[1] as List<DailySupplierPayment>,
      supplierReturns: supplierReturns,
      voidedOrders: voidedOrders,
      voidCount: voidedOrders.length,
      shiftCount: shifts.length,
      openShiftCount: shifts
          .where((r) => r['actual_cash_cents'] == null)
          .length,
      openingCashCents: openingCash,
      expectedCashCents: expectedCash,
      actualCashCents: actualCash,
    );
  }

  Future<T> _safe<T>(Future<T> Function() action, T fallback) async {
    try {
      return await action();
    } catch (_) {
      return fallback;
    }
  }

  Future<void> _exportPdf(DailyExtrasSummary extras) async {
    final dayIso = BusinessDate.iso(widget.date);
    final settings = await ReportPresentationSettings.load();
    final logo = await reportPdfLogo(settings.showLogo);
    final bytes = await buildDailyReportPdf(
      date: widget.date,
      report: widget.report,
      extras: extras,
      products: widget.topProducts,
      settings: settings,
      logo: logo,
    );
    final path = await FilePicker.saveFile(
      dialogTitle: 'Save daily report PDF',
      fileName:
          'daily_report_${dayIso}_${DateTime.now().millisecondsSinceEpoch}.pdf',
      bytes: bytes,
      mimeType: 'application/pdf',
    );
    if (path == null || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Daily PDF saved: $path')));
  }

  String _label(String key) => dailyReportLabel(key);

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final totalInflows = report.sales + report.income;
    final incomeEntries = report.entries
        .where((e) => e.type == 'income' && !e.voided)
        .toList(growable: false);
    final expenseEntries = report.entries
        .where((e) => e.type == 'expense' && !e.voided)
        .toList(growable: false);

    return FutureBuilder<DailyExtrasSummary>(
      future: _extrasFuture,
      initialData: widget.extrasSummary,
      builder: (context, snapshot) {
        final extras = snapshot.data ?? DailyExtrasSummary.empty;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Daily summary · ${BusinessDate.iso(widget.date)}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: PosPalette.of(context).muted,
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _exportPdf(extras),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: Text('Export PDF'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _summaryCards(report, totalInflows, extras.profit),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (context, box) {
                final sideBySide = box.maxWidth >= 820;
                final incomeCard = _incomeSection(report, incomeEntries);
                final expenseCard = _expenseSection(
                  report,
                  expenseEntries,
                  extras.supplierPayments,
                );
                if (sideBySide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: incomeCard),
                      const SizedBox(width: 18),
                      Expanded(child: expenseCard),
                    ],
                  );
                }
                return Column(
                  children: [
                    incomeCard,
                    const SizedBox(height: 18),
                    expenseCard,
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            _operationsAndDrawerSection(report, extras),
            const SizedBox(height: 18),
            _returnsAndVoidsSection(extras),
            const SizedBox(height: 18),
            _soldItemsSection(),
          ],
        );
      },
    );
  }

  Widget _summaryCards(
    BusinessReport report,
    int totalInflows,
    DailyProfitSummary profit,
  ) {
    final profitValue = !profit.available
        ? 'N/A'
        : profit.realizedProfitCents != null
        ? money(profit.realizedProfitCents!)
        : 'N/A';
    final profitNote = !profit.available
        ? 'Apply costing_profit_architecture.sql for cost snapshots'
        : profit.realizedProfitCents != null
        ? 'Known cost ${money(profit.knownCostCents)}'
        : '${profit.unknownLines} line(s) missing cost · Known ${money(profit.knownCostCents)}';

    final cards = [
      (
        'Net sales',
        money(report.sales),
        '${report.orderCount} completed · ${money(report.discount)} discounts',
        Icons.payments_outlined,
        AppTheme.posGreen,
      ),
      (
        'Other income',
        money(report.income),
        'Total inflows ${money(totalInflows)}',
        Icons.add_circle_outline,
        Colors.lightBlueAccent,
      ),
      (
        'Expenses / paid out',
        money(report.expense),
        '${report.expenses.length} categories',
        Icons.account_balance_wallet_outlined,
        AdminDashboard.orange,
      ),
      (
        'Realized gross profit',
        profitValue,
        profitNote,
        Icons.trending_up_rounded,
        profit.realizedProfitCents != null && profit.realizedProfitCents! < 0
            ? Colors.redAccent
            : AppTheme.posGreen,
      ),
      (
        'Net balance',
        money(report.net),
        'Sales + other income − expenses',
        Icons.balance_rounded,
        report.net < 0 ? Colors.redAccent : AppTheme.posGreen,
      ),
    ];

    return LayoutBuilder(
      builder: (context, box) {
        // Five concise KPIs fit cleanly across the standard tablet workspace;
        // narrower layouts step down without leaving a partially wrapped row.
        final columns = box.maxWidth >= 1120
            ? 5
            : box.maxWidth >= 880
            ? 4
            : box.maxWidth >= 620
            ? 3
            : 2;
        const gap = 10.0;
        final width = (box.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final c in cards)
              SizedBox(
                width: width,
                child: DashboardPanel(
                  compact: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(c.$4, color: c.$5, size: 20),
                      const SizedBox(height: 7),
                      Text(
                        c.$1,
                        style: TextStyle(
                          fontSize: 12,
                          color: PosPalette.of(context).muted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          c.$2,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: c.$5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        c.$3,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: PosPalette.of(context).muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _incomeSection(
    BusinessReport report,
    List<FinanceEntry> incomeEntries,
  ) => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'What came in',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Payment methods, service types, and other income on this day',
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
        ),
        const SizedBox(height: 16),
        Text(
          'BY PAYMENT METHOD',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: AppTheme.posGreen,
          ),
        ),
        const SizedBox(height: 8),
        if (report.payments.isEmpty)
          Text(
            'No completed sales on this day.',
            style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
          )
        else
          for (final p in report.payments)
            _lineRow(
              _label(p.label),
              '${p.count} orders',
              money(p.amountCents),
              AppTheme.posGreen,
            ),
        const SizedBox(height: 14),
        Text(
          'BY SERVICE TYPE',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: Colors.lightBlueAccent,
          ),
        ),
        const SizedBox(height: 8),
        if (report.orderTypes.isEmpty)
          Text(
            'No service breakdown recorded.',
            style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
          )
        else
          for (final s in report.orderTypes)
            _lineRow(
              _label(s.label),
              '${s.count} orders',
              money(s.amountCents),
              Colors.lightBlueAccent,
            ),
        if (incomeEntries.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'OTHER INCOME ENTRIES',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: Colors.lightBlueAccent,
            ),
          ),
          const SizedBox(height: 8),
          for (final e in incomeEntries)
            _lineRow(
              e.category,
              e.note.isEmpty ? 'Recorded income' : e.note,
              money(e.amountCents),
              Colors.lightBlueAccent,
            ),
        ],
      ],
    ),
  );

  Widget _expenseSection(
    BusinessReport report,
    List<FinanceEntry> expenseEntries,
    List<DailySupplierPayment> supplierPayments,
  ) => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'What was paid out',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Expenses and supplier payments recorded on this day',
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
        ),
        const SizedBox(height: 16),
        Text(
          'BY CATEGORY',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: AdminDashboard.orange,
          ),
        ),
        const SizedBox(height: 8),
        if (report.expenses.isEmpty)
          Text(
            'No expenses recorded on this day.',
            style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
          )
        else
          for (final e in report.expenses)
            _lineRow(
              e.label,
              '${e.count} ${e.count == 1 ? 'entry' : 'entries'}',
              money(e.amountCents),
              AdminDashboard.orange,
            ),
        if (supplierPayments.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'SUPPLIER PAYMENTS (INCLUDED IN EXPENSES)',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: Colors.amberAccent,
            ),
          ),
          const SizedBox(height: 8),
          for (final sp in supplierPayments)
            _lineRow(
              sp.supplierName,
              'Purchase #${sp.purchaseNumber}${sp.invoice.isEmpty ? '' : ' · Inv ${sp.invoice}'} · ${_label(sp.method)}',
              money(sp.amountCents),
              Colors.amberAccent,
            ),
        ],
        if (expenseEntries.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'ITEMIZED PAYOUTS',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: AdminDashboard.orange,
            ),
          ),
          const SizedBox(height: 8),
          for (final e in expenseEntries)
            _lineRow(
              e.category,
              e.note.isEmpty ? 'No note' : e.note,
              money(e.amountCents),
              AdminDashboard.orange,
            ),
        ],
      ],
    ),
  );

  Widget _operationsAndDrawerSection(
    BusinessReport report,
    DailyExtrasSummary extras,
  ) => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Day operations & cash drawer',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Voids, discounts, and cashier shift cash reconciliation for this day',
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 14,
          runSpacing: 12,
          children: [
            _miniStat(
              'Voided orders',
              '${extras.voidCount}',
              extras.voidCount > 0 ? Colors.orangeAccent : AppTheme.posGreen,
            ),
            _miniStat(
              'Discounts given',
              money(report.discount),
              Colors.orangeAccent,
            ),
            _miniStat(
              'Cashier shifts',
              extras.shiftCount == 0
                  ? 'No shift'
                  : '${extras.shiftCount} shift(s)',
              Colors.lightBlueAccent,
            ),
            if (extras.shiftCount > 0) ...[
              _miniStat(
                'Shift status',
                '${extras.closedShiftCount} closed / ${extras.openShiftCount} open',
                Colors.lightBlueAccent,
              ),
              _miniStat(
                'Opening float',
                money(extras.openingCashCents),
                Colors.lightBlueAccent,
              ),
              _miniStat(
                'Expected cash',
                money(extras.expectedCashCents),
                AppTheme.posGreen,
              ),
              _miniStat(
                'Actual cash (closed)',
                extras.actualCashCents == null
                    ? 'Shift open'
                    : money(extras.actualCashCents!),
                extras.actualCashCents == null
                    ? Colors.orangeAccent
                    : AppTheme.posGreen,
              ),
            ],
          ],
        ),
      ],
    ),
  );

  Widget _miniStat(String label, String value, Color color) => Container(
    width: 154,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: PosPalette.of(context).panel,
      border: Border.all(color: PosPalette.of(context).border),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 11),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),
      ],
    ),
  );

  Widget _returnsAndVoidsSection(DailyExtrasSummary extras) => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Returns & voids on this day',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Supplier stock returns and voided customer bills recorded on this day',
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
        ),
        const SizedBox(height: 14),
        if (extras.supplierReturns.isEmpty && extras.voidedOrders.isEmpty)
          Text(
            'No stock returns or voided bills on this day.',
            style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
          )
        else ...[
          if (extras.supplierReturns.isNotEmpty) ...[
            Text(
              'SUPPLIER STOCK RETURNS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Colors.amberAccent,
              ),
            ),
            const SizedBox(height: 8),
            for (final sr in extras.supplierReturns)
              _lineRow(
                '${sr.supplierName} · Return #${sr.returnNumber}',
                sr.note.isEmpty ? 'Stock returned to supplier' : sr.note,
                money(sr.amountCents),
                Colors.amberAccent,
              ),
            if (extras.voidedOrders.isNotEmpty) const SizedBox(height: 14),
          ],
          if (extras.voidedOrders.isNotEmpty) ...[
            Text(
              'VOIDED / RETURNED BILLS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Colors.redAccent,
              ),
            ),
            const SizedBox(height: 8),
            for (final v in extras.voidedOrders)
              _lineRow(
                'Voided (${_label(v.method)})',
                v.reason,
                money(v.amountCents),
                Colors.redAccent,
              ),
          ],
        ],
      ],
    ),
  );

  Widget _soldItemsSection() => DashboardPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Items sold on this day',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Menu items sold during the selected business day',
          style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
        ),
        const SizedBox(height: 14),
        if (widget.topProducts.isEmpty)
          Text(
            'No items sold on this day.',
            style: TextStyle(color: PosPalette.of(context).muted, fontSize: 12),
          )
        else
          for (final item in widget.topProducts)
            _lineRow(
              item.name,
              '${item.quantity} sold',
              money(item.amountCents),
              AppTheme.posGreen,
            ),
      ],
    ),
  );

  Widget _lineRow(String title, String subtitle, String amount, Color color) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: PosPalette.of(context).muted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              amount,
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      );
}
