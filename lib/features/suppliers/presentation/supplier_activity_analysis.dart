import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../accounts/data/business_report.dart';

class SupplierActivityAnalysisDialog extends StatelessWidget {
  const SupplierActivityAnalysisDialog({
    super.key,
    required this.supplierName,
    required this.range,
    required this.purchases,
    required this.returns,
  });

  final String supplierName;
  final ReportRange range;
  final List<Map<String, dynamic>> purchases;
  final List<Map<String, dynamic>> returns;

  DateTime? _date(dynamic raw) => DateTime.tryParse(raw?.toString() ?? '');

  bool _inRange(DateTime? date) =>
      date != null && !date.isBefore(range.start) && !date.isAfter(range.end);

  _SupplierAnalysis get _analysis {
    final events = <_SupplierEvent>[];
    var purchased = 0;
    var paid = 0;
    var returned = 0;
    var outstanding = 0;
    var paymentCount = 0;
    final paidInvoices = <String>{};
    final paymentDelays = <int>[];

    for (final purchase in purchases) {
      final purchaseDate = _date(purchase['purchase_date']);
      final purchaseNumber = purchase['purchase_number']?.toString() ?? '—';
      final purchaseId = purchase['id']?.toString() ?? purchaseNumber;
      outstanding += (purchase['balance_cents'] as num? ?? 0).toInt();
      if (_inRange(purchaseDate)) {
        final amount = (purchase['total_cents'] as num? ?? 0).toInt();
        purchased += amount;
        events.add(
          _SupplierEvent(
            date: purchaseDate!,
            type: _SupplierEventType.purchase,
            amount: amount,
            title: 'Purchase #$purchaseNumber',
            detail: (purchase['supplier_invoice'] as String? ?? '').isEmpty
                ? 'Stock ordered'
                : 'Invoice ${purchase['supplier_invoice']}',
          ),
        );
      }
      for (final payment
          in (purchase['payments'] as List? ?? const <dynamic>[])) {
        final row = payment as Map<String, dynamic>;
        final paymentDate = _date(row['payment_date']);
        if (!_inRange(paymentDate)) continue;
        final amount = (row['amount_cents'] as num? ?? 0).toInt();
        paid += amount;
        paymentCount++;
        paidInvoices.add(purchaseId);
        if (purchaseDate != null) {
          paymentDelays.add(
            math.max(0, paymentDate!.difference(purchaseDate).inDays),
          );
        }
        events.add(
          _SupplierEvent(
            date: paymentDate!,
            type: _SupplierEventType.payment,
            amount: amount,
            title: 'Payment · Purchase #$purchaseNumber',
            detail: _paymentMethod(row['payment_method']?.toString() ?? ''),
          ),
        );
      }
    }

    for (final supplierReturn in returns) {
      final returnDate = _date(supplierReturn['return_date']);
      if (!_inRange(returnDate)) continue;
      final amount = (supplierReturn['total_cents'] as num? ?? 0).toInt();
      returned += amount;
      events.add(
        _SupplierEvent(
          date: returnDate!,
          type: _SupplierEventType.supplierReturn,
          amount: amount,
          title: 'Return #${supplierReturn['return_number'] ?? '—'}',
          detail: supplierReturn['purchase_number'] == null
              ? 'Returned supplier stock'
              : 'From Purchase #${supplierReturn['purchase_number']}',
        ),
      );
    }
    events.sort((a, b) {
      final byDate = b.date.compareTo(a.date);
      return byDate != 0 ? byDate : a.type.index.compareTo(b.type.index);
    });
    final averageDelay = paymentDelays.isEmpty
        ? null
        : (paymentDelays.reduce((a, b) => a + b) / paymentDelays.length)
              .round();
    return _SupplierAnalysis(
      events: events,
      purchased: purchased,
      paid: paid,
      returned: returned,
      outstanding: math.max(0, outstanding),
      paymentCount: paymentCount,
      paidInvoiceCount: paidInvoices.length,
      averagePaymentDelay: averageDelay,
    );
  }

  static String _paymentMethod(String method) => switch (method) {
    'bank_transfer' => 'Bank transfer',
    'card' => 'Card',
    'cash_drawer' => 'Cash - Cash drawer',
    'cash' => 'Cash',
    _ => method.isEmpty ? 'Payment' : method,
  };

  @override
  Widget build(BuildContext context) {
    final analysis = _analysis;
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120, maxHeight: 820),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 12, 12),
              child: Row(
                children: [
                  const Icon(
                    Icons.analytics_outlined,
                    color: AppTheme.posGreen,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Supplier activity · $supplierName',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${BusinessDate.iso(range.start)} → ${BusinessDate.iso(range.end)}',
                          style: const TextStyle(
                            color: Color(0xFF99A69B),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        _Metric(
                          label: 'Stock ordered',
                          cents: analysis.purchased,
                          color: const Color(0xFF41C8FF),
                        ),
                        _Metric(
                          label: 'Paid in period',
                          cents: analysis.paid,
                          color: AppTheme.posGreen,
                        ),
                        _Metric(
                          label: 'Returned value',
                          cents: analysis.returned,
                          color: const Color(0xFFEAA263),
                        ),
                        _Metric(
                          label: 'Still due · shown invoices',
                          cents: analysis.outstanding,
                          color: Colors.orangeAccent,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      analysis.paymentCount == 0
                          ? 'No supplier payments were recorded in this period.'
                          : '${analysis.paymentCount} payment${analysis.paymentCount == 1 ? '' : 's'} across ${analysis.paidInvoiceCount} invoice${analysis.paidInvoiceCount == 1 ? '' : 's'}${analysis.averagePaymentDelay == null ? '' : ' · average ${analysis.averagePaymentDelay} days after purchase'}.',
                      style: const TextStyle(
                        color: Color(0xFFB9C3BB),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 20),
                    _SupplierTimelineChart(
                      range: range,
                      events: analysis.events,
                    ),
                    const SizedBox(height: 22),
                    const Text(
                      'Activity details',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    const Text(
                      'Exact purchase, payment and return dates in the selected period.',
                      style: TextStyle(color: Color(0xFF99A69B), fontSize: 11),
                    ),
                    const SizedBox(height: 12),
                    if (analysis.events.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Text('No supplier activity in this period.'),
                      )
                    else
                      for (final event in analysis.events)
                        _EventRow(event: event),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SupplierAnalysis {
  const _SupplierAnalysis({
    required this.events,
    required this.purchased,
    required this.paid,
    required this.returned,
    required this.outstanding,
    required this.paymentCount,
    required this.paidInvoiceCount,
    required this.averagePaymentDelay,
  });
  final List<_SupplierEvent> events;
  final int purchased, paid, returned, outstanding;
  final int paymentCount, paidInvoiceCount;
  final int? averagePaymentDelay;
}

enum _SupplierEventType { purchase, payment, supplierReturn }

class _SupplierEvent {
  const _SupplierEvent({
    required this.date,
    required this.type,
    required this.amount,
    required this.title,
    required this.detail,
  });
  final DateTime date;
  final _SupplierEventType type;
  final int amount;
  final String title, detail;
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.cents,
    required this.color,
  });
  final String label;
  final int cents;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 230,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(11),
      border: Border.all(color: color.withValues(alpha: .22)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: Color(0xFF99A69B), fontSize: 11),
        ),
        const SizedBox(height: 6),
        Text(
          money(cents),
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
      ],
    ),
  );
}

class _SupplierTimelineChart extends StatelessWidget {
  const _SupplierTimelineChart({required this.range, required this.events});
  final ReportRange range;
  final List<_SupplierEvent> events;

  bool get _monthly => range.end.difference(range.start).inDays > 62;

  String _key(DateTime date) => _monthly
      ? '${date.year}-${date.month.toString().padLeft(2, '0')}'
      : BusinessDate.iso(date);

  List<_SupplierBucket> get _buckets {
    final values = <String, _SupplierBucket>{};
    var date = range.start;
    while (!date.isAfter(range.end)) {
      final key = _key(date);
      values.putIfAbsent(key, () => _SupplierBucket(key));
      date = _monthly
          ? DateTime.utc(date.year, date.month + 1)
          : date.add(const Duration(days: 1));
    }
    for (final event in events) {
      final bucket = values[_key(event.date)];
      if (bucket == null) continue;
      switch (event.type) {
        case _SupplierEventType.purchase:
          bucket.purchased += event.amount;
        case _SupplierEventType.payment:
          bucket.paid += event.amount;
        case _SupplierEventType.supplierReturn:
          bucket.returned += event.amount;
      }
    }
    return values.values.toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final buckets = _buckets;
    final maximum = buckets.fold<int>(
      1,
      (result, row) => math.max(
        result,
        math.max(row.purchased, math.max(row.paid, row.returned)),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Purchases, payments & returns over time',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 9),
        const Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            _Legend('Stock ordered', Color(0xFF41C8FF)),
            _Legend('Paid', AppTheme.posGreen),
            _Legend('Returned', Color(0xFFEAA263)),
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 215,
          child: CustomPaint(
            painter: _SupplierTimelinePainter(
              buckets: buckets,
              maximum: maximum,
              monthly: _monthly,
            ),
          ),
        ),
      ],
    );
  }
}

class _SupplierBucket {
  _SupplierBucket(this.label);
  final String label;
  int purchased = 0, paid = 0, returned = 0;
}

class _SupplierTimelinePainter extends CustomPainter {
  const _SupplierTimelinePainter({
    required this.buckets,
    required this.maximum,
    required this.monthly,
  });

  final List<_SupplierBucket> buckets;
  final int maximum;
  final bool monthly;

  static const _purchaseColor = Color(0xFF41C8FF);
  static const _returnColor = Color(0xFFEAA263);

  @override
  void paint(Canvas canvas, Size size) {
    if (buckets.isEmpty || size.width <= 0 || size.height <= 0) return;
    const labelHeight = 25.0;
    const plotTop = 6.0;
    final plotBottom = size.height - labelHeight;
    final plotHeight = math.max(1.0, plotBottom - plotTop);
    final cellWidth = size.width / buckets.length;
    final groupWidth = math.min(48.0, cellWidth * .78);
    final gap = groupWidth >= 12 ? math.min(3.0, groupWidth * .08) : 0.0;
    final barWidth = math.max(.65, (groupWidth - gap * 2) / 3);

    canvas.drawLine(
      Offset(0, plotBottom),
      Offset(size.width, plotBottom),
      Paint()
        ..color = Colors.white.withValues(alpha: .08)
        ..strokeWidth = 1,
    );

    for (var index = 0; index < buckets.length; index++) {
      final bucket = buckets[index];
      final start = index * cellWidth + (cellWidth - groupWidth) / 2;
      _drawBar(
        canvas,
        start,
        barWidth,
        bucket.purchased,
        plotTop,
        plotBottom,
        plotHeight,
        _purchaseColor,
      );
      _drawBar(
        canvas,
        start + barWidth + gap,
        barWidth,
        bucket.paid,
        plotTop,
        plotBottom,
        plotHeight,
        AppTheme.posGreen,
      );
      _drawBar(
        canvas,
        start + (barWidth + gap) * 2,
        barWidth,
        bucket.returned,
        plotTop,
        plotBottom,
        plotHeight,
        _returnColor,
      );
    }

    final labelSlots = math.max(2, (size.width / 64).floor());
    final labelStep = math.max(1, (buckets.length / labelSlots).ceil());
    for (var index = 0; index < buckets.length; index++) {
      if (index % labelStep != 0 && index != buckets.length - 1) continue;
      final raw = buckets[index].label;
      final label = monthly ? raw : raw.substring(5);
      final painter = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(color: Color(0xFFB9C3BB), fontSize: 9),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final center = (index + .5) * cellWidth;
      final dx = (center - painter.width / 2)
          .clamp(0.0, math.max(0.0, size.width - painter.width))
          .toDouble();
      painter.paint(canvas, Offset(dx, plotBottom + 7));
    }
  }

  void _drawBar(
    Canvas canvas,
    double left,
    double width,
    int value,
    double plotTop,
    double plotBottom,
    double plotHeight,
    Color color,
  ) {
    final height = value == 0
        ? 1.2
        : math.max(3.0, plotHeight * value / maximum);
    final rect = Rect.fromLTWH(
      left,
      math.max(plotTop, plotBottom - height),
      width,
      math.min(height, plotHeight),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(math.min(3, width / 2))),
      Paint()..color = color.withValues(alpha: value == 0 ? .16 : .86),
    );
  }

  @override
  bool shouldRepaint(covariant _SupplierTimelinePainter oldDelegate) =>
      oldDelegate.buckets != buckets ||
      oldDelegate.maximum != maximum ||
      oldDelegate.monthly != monthly;
}

class _Legend extends StatelessWidget {
  const _Legend(this.label, this.color);
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 5),
      Text(label, style: const TextStyle(fontSize: 11)),
    ],
  );
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event});
  final _SupplierEvent event;

  Color get _color => switch (event.type) {
    _SupplierEventType.purchase => const Color(0xFF41C8FF),
    _SupplierEventType.payment => AppTheme.posGreen,
    _SupplierEventType.supplierReturn => const Color(0xFFEAA263),
  };

  IconData get _icon => switch (event.type) {
    _SupplierEventType.purchase => Icons.inventory_2_outlined,
    _SupplierEventType.payment => Icons.payments_outlined,
    _SupplierEventType.supplierReturn => Icons.keyboard_return,
  };

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 11),
    decoration: BoxDecoration(
      border: Border(
        bottom: BorderSide(color: Colors.white.withValues(alpha: .06)),
      ),
    ),
    child: Row(
      children: [
        Icon(_icon, color: _color, size: 20),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                event.title,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              Text(
                '${BusinessDate.iso(event.date)} · ${event.detail}',
                style: const TextStyle(color: Color(0xFF99A69B), fontSize: 11),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Text(
          money(event.amount),
          style: TextStyle(color: _color, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );
}
