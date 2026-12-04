import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pos_dialog.dart';
import '../../accounts/data/business_report.dart';

/// Currency series use the left axis; completed-order counts use the right.
/// Every interaction selects an actual server bucket, never an interpolated value.
class BusinessTrendChart extends StatefulWidget {
  const BusinessTrendChart({
    super.key,
    required this.points,
    this.monthly = false,
    this.hourly = false,
  });
  final List<TrendPoint> points;
  final bool monthly, hourly;
  static const salesColor = AppTheme.posGreen;
  static const incomeColor = Colors.lightBlueAccent;
  static const expenseColor = Color(0xFFEAA263);
  static const ordersColor = Color(0xFFB49CFF);
  @override
  State<BusinessTrendChart> createState() => _BusinessTrendChartState();
}

class _BusinessTrendChartState extends State<BusinessTrendChart>
    with SingleTickerProviderStateMixin {
  int? _selected;
  late final AnimationController _revealController;
  late final Animation<double> _reveal;
  static const _height = 198.0;
  static const _inset = 8.0;
  @override
  void initState() {
    super.initState();
    _revealController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    );
    _reveal = CurvedAnimation(
      parent: _revealController,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _revealController.value = 1;
    } else if (_revealController.isDismissed) {
      _revealController.forward();
    }
  }

  @override
  void dispose() {
    _revealController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant BusinessTrendChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_samePoints(oldWidget.points, widget.points) ||
        oldWidget.monthly != widget.monthly ||
        oldWidget.hourly != widget.hourly) {
      _selected = null;
      if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
        _revealController.value = 1;
      } else {
        _revealController.forward(from: 0);
      }
    }
  }

  void _select(int index) {
    if (_selected != index) setState(() => _selected = index);
  }

  void _at(Offset position, double width) {
    final index = widget.points.length == 1
        ? 0
        : ((position.dx - _inset) /
                  math.max(1, width - _inset * 2) *
                  (widget.points.length - 1))
              .round()
              .clamp(0, widget.points.length - 1);
    _select(index);
  }

  String _date(DateTime date, MaterialLocalizations locale) => widget.hourly
      ? '${BusinessDate.iso(date)} · ${_hourLabel(date.hour)}'
      : widget.monthly
      ? locale.formatMonthYear(date)
      : BusinessDate.iso(date);

  @override
  Widget build(BuildContext context) {
    final points = widget.points;
    final hasOrders =
        points.isNotEmpty && points.every((p) => p.orderCount != null);
    final moneyMax = points.fold<int>(
      1,
      (maximum, p) =>
          math.max(maximum, math.max(p.sales, math.max(p.income, p.expense))),
    );
    final ordersMax = math.max(
      4,
      ((points.fold<int>(
                    0,
                    (maximum, p) => math.max(maximum, p.orderCount ?? 0),
                  ) +
                  3) ~/
              4) *
          4,
    );
    final locale = MaterialLocalizations.of(context);
    final axisWidth = MediaQuery.textScalerOf(
      context,
    ).scale(44).clamp(44.0, 76.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Sales & orders overview',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        const Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            _ChartLegend('Sales', BusinessTrendChart.salesColor),
            _ChartLegend('Other income', BusinessTrendChart.incomeColor),
            _ChartLegend('Expenses', BusinessTrendChart.expenseColor),
            _ChartLegend('Orders · right axis', BusinessTrendChart.ordersColor),
          ],
        ),
        if (points.isEmpty)
          const SizedBox(
            height: 200,
            child: Center(child: Text('No activity in this period.')),
          )
        else ...[
          if (!hasOrders)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                'Order counts are unavailable in this timeline. Other values are shown.',
                style: TextStyle(color: Color(0xFFEAA263), fontSize: 11),
              ),
            ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Amount (Rs.)',
                style: TextStyle(
                  color: PosPalette.of(context).muted,
                  fontSize: 10,
                ),
              ),
              const Text(
                'Orders',
                style: TextStyle(
                  color: BusinessTrendChart.ordersColor,
                  fontSize: 10,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _Axis(
                width: axisWidth,
                height: _height,
                labels: List.generate(
                  5,
                  (i) => _amountAxis((moneyMax * (4 - i) / 4).round()),
                ),
              ),
              Expanded(
                child: SizedBox(
                  height: _height,
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final width = box.maxWidth;
                      final indices = _ticks(
                        width,
                        points.length,
                        MediaQuery.textScalerOf(context).scale(1),
                      );
                      final selected = _selected == null
                          ? null
                          : points[_selected!];
                      final x = _selected == null
                          ? 0.0
                          : _x(_selected!, points.length, width);
                      final tooltipWidth = math.min(250.0, width);
                      return MouseRegion(
                        cursor: SystemMouseCursors.click,
                        onHover: (event) => _at(event.localPosition, width),
                        child: GestureDetector(
                          key: const ValueKey('business-trend-plot'),
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (event) => _at(event.localPosition, width),
                          onHorizontalDragStart: (event) =>
                              _at(event.localPosition, width),
                          onHorizontalDragUpdate: (event) =>
                              _at(event.localPosition, width),
                          child: Stack(
                            clipBehavior: Clip.hardEdge,
                            children: [
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _BusinessTrendPainter(
                                    points,
                                    moneyMax,
                                    ordersMax,
                                    hasOrders,
                                    _selected,
                                    indices,
                                    gridColor: PosPalette.of(context).border,
                                    reveal: _reveal,
                                  ),
                                ),
                              ),
                              if (selected != null)
                                Positioned(
                                  left: (x - tooltipWidth / 2).clamp(
                                    0.0,
                                    math.max(0, width - tooltipWidth),
                                  ),
                                  top: 8,
                                  width: tooltipWidth,
                                  child: IgnorePointer(
                                    child: Container(
                                      key: const ValueKey('chart-details'),
                                      constraints: const BoxConstraints(
                                        maxHeight: _height - 16,
                                      ),
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: PosPalette.of(context).panel,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: AppTheme.posGreen.withValues(
                                            alpha: .55,
                                          ),
                                        ),
                                        boxShadow: const [
                                          BoxShadow(
                                            color: Colors.black38,
                                            blurRadius: 12,
                                          ),
                                        ],
                                      ),
                                      child: SingleChildScrollView(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              _date(selected.date, locale),
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            _value(
                                              'Sales',
                                              money(selected.sales),
                                              BusinessTrendChart.salesColor,
                                            ),
                                            _value(
                                              'Other income',
                                              money(selected.income),
                                              BusinessTrendChart.incomeColor,
                                            ),
                                            _value(
                                              'Expenses',
                                              money(selected.expense),
                                              BusinessTrendChart.expenseColor,
                                            ),
                                            _value(
                                              'Orders',
                                              selected.orderCount?.toString() ??
                                                  'Unavailable',
                                              BusinessTrendChart.ordersColor,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              _Axis(
                width: axisWidth,
                height: _height,
                right: true,
                labels: List.generate(
                  5,
                  (i) => hasOrders ? '${ordersMax * (4 - i) ~/ 4}' : '—',
                ),
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: axisWidth),
            child: SizedBox(
              height: MediaQuery.textScalerOf(context).scale(26) + 14,
              child: LayoutBuilder(
                builder: (context, box) {
                  final width = box.maxWidth;
                  final labelWidth = math.min(
                    width,
                    MediaQuery.textScalerOf(context).scale(58),
                  );
                  final indices = _ticks(
                    width,
                    points.length,
                    MediaQuery.textScalerOf(context).scale(1),
                  );
                  return Stack(
                    children: [
                      for (final index in indices)
                        Positioned(
                          left:
                              (_x(index, points.length, width) - labelWidth / 2)
                                  .clamp(0.0, math.max(0, width - labelWidth)),
                          top: 8,
                          width: labelWidth,
                          child: Text(
                            _tickDate(
                              points[index].date,
                              widget.monthly,
                              points.first.date.year != points.last.date.year,
                              hourly: widget.hourly,
                            ),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 10,
                              color: PosPalette.of(context).muted,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Previous chart point',
                onPressed: _selected == 0
                    ? null
                    : () => _select((_selected ?? points.length) - 1),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  _selected == null
                      ? 'Tap or hover a date to view details'
                      : _date(points[_selected!].date, locale),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: PosPalette.of(context).muted,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next chart point',
                onPressed: _selected == points.length - 1
                    ? null
                    : () => _select((_selected ?? -1) + 1),
                icon: const Icon(Icons.chevron_right),
              ),
              if (_selected != null)
                IconButton(
                  tooltip: 'Hide chart details',
                  onPressed: () => setState(() => _selected = null),
                  icon: const Icon(Icons.close, size: 18),
                ),
            ],
          ),
          if (_selected != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _showDetails(points[_selected!]),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('View full details'),
              ),
            ),
        ],
      ],
    );
  }

  Widget _value(String label, String value, Color color) => Text(
    '$label: $value',
    style: TextStyle(color: color, fontSize: 11, height: 1.45),
  );

  Future<void> _showDetails(TrendPoint point) => showPosDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: PosDialogHeader(
        icon: Icons.insights_outlined,
        title: _date(point.date, MaterialLocalizations.of(context)),
        subtitle: 'Sales and orders in this period',
        onClose: () => Navigator.pop(context),
      ),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sales: ${money(point.sales)}',
              style: const TextStyle(
                color: BusinessTrendChart.salesColor,
                fontSize: 15,
                height: 1.8,
              ),
            ),
            Text(
              'Other income: ${money(point.income)}',
              style: const TextStyle(
                color: BusinessTrendChart.incomeColor,
                fontSize: 15,
                height: 1.8,
              ),
            ),
            Text(
              'Expenses: ${money(point.expense)}',
              style: const TextStyle(
                color: BusinessTrendChart.expenseColor,
                fontSize: 15,
                height: 1.8,
              ),
            ),
            Text(
              'Orders: ${point.orderCount?.toString() ?? 'Unavailable'}',
              style: const TextStyle(
                color: BusinessTrendChart.ordersColor,
                fontSize: 15,
                height: 1.8,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

bool _samePoints(List<TrendPoint> a, List<TrendPoint> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].date != b[i].date ||
        a[i].sales != b[i].sales ||
        a[i].income != b[i].income ||
        a[i].expense != b[i].expense ||
        a[i].orderCount != b[i].orderCount) {
      return false;
    }
  }
  return true;
}

class _ChartLegend extends StatelessWidget {
  const _ChartLegend(this.label, this.color);
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.circle, size: 8, color: color),
      const SizedBox(width: 6),
      Text(label, style: TextStyle(color: color, fontSize: 11)),
    ],
  );
}

class _Axis extends StatelessWidget {
  const _Axis({
    required this.width,
    required this.height,
    required this.labels,
    this.right = false,
  });
  final double width, height;
  final List<String> labels;
  final bool right;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: Padding(
      padding: EdgeInsets.fromLTRB(right ? 6 : 0, 0, right ? 0 : 6, 0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: right
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: labels
            .map(
              (label) => SizedBox(
                height: 16,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 10,
                      color: right
                          ? BusinessTrendChart.ordersColor
                          : PosPalette.of(context).muted,
                    ),
                  ),
                ),
              ),
            )
            .toList(),
      ),
    ),
  );
}

List<int> _ticks(double width, int length, double scale) {
  final slots = math.min(
    length,
    math.max(2, (width / (72 * scale)).floor() + 1),
  );
  if (slots <= 1) return [0];
  return List.generate(slots, (i) => (i * (length - 1) / (slots - 1)).round());
}

double _x(int index, int length, double width) => length == 1
    ? width / 2
    : 8 + index * math.max(0, width - 16) / (length - 1);
double _y(int value, int maximum, double height) =>
    height - 8 - (value / maximum).clamp(0, 1) * (height - 16);
String _amountAxis(int cents) => cents >= 100000000
    ? '${(cents / 100000000).toStringAsFixed(1)}m'
    : cents >= 100000
    ? '${(cents / 100000).toStringAsFixed(1)}k'
    : (cents / 100).toStringAsFixed(cents < 10000 ? 1 : 0);
String _hourLabel(int hour) {
  if (hour == 0) return '12 AM';
  if (hour < 12) return '$hour AM';
  if (hour == 12) return '12 PM';
  return '${hour - 12} PM';
}

String _tickDate(
  DateTime date,
  bool monthly,
  bool showYear, {
  bool hourly = false,
}) {
  if (hourly) return _hourLabel(date.hour);
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return monthly
      ? '${months[date.month - 1]}\n${date.year}'
      : '${BusinessDate.iso(date).substring(5)}${showYear ? '\n${date.year}' : ''}';
}

class _BusinessTrendPainter extends CustomPainter {
  _BusinessTrendPainter(
    this.points,
    this.moneyMax,
    this.ordersMax,
    this.hasOrders,
    this.selected,
    this.ticks, {
    required this.gridColor,
    required this.reveal,
  }) : super(repaint: reveal);
  final List<TrendPoint> points;
  final int moneyMax, ordersMax;
  final bool hasOrders;
  final int? selected;
  final List<int> ticks;
  final Color gridColor;
  final Animation<double> reveal;
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i < 5; i++) {
      final y = 8 + (size.height - 16) * i / 4;
      canvas.drawLine(Offset(8, y), Offset(size.width - 8, y), grid);
    }
    for (final index in ticks) {
      final x = _x(index, points.length, size.width);
      canvas.drawLine(Offset(x, 8), Offset(x, size.height - 8), grid);
    }
    if (selected != null) {
      final x = _x(selected!, points.length, size.width);
      canvas.drawLine(
        Offset(x, 8),
        Offset(x, size.height - 8),
        Paint()
          ..color = gridColor.withValues(alpha: .8)
          ..strokeWidth = 1,
      );
    }
    final series = <(Color, int Function(TrendPoint), int)>[
      (BusinessTrendChart.salesColor, (p) => p.sales, moneyMax),
      (BusinessTrendChart.incomeColor, (p) => p.income, moneyMax),
      (BusinessTrendChart.expenseColor, (p) => p.expense, moneyMax),
      if (hasOrders)
        (BusinessTrendChart.ordersColor, (p) => p.orderCount!, ordersMax),
    ];
    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(0, 0, size.width * reveal.value, size.height),
    );
    final baseline = size.height - 8;
    final paths = <Path>[];
    for (final line in series) {
      final path = Path();
      for (var i = 0; i < points.length; i++) {
        final point = Offset(
          _x(i, points.length, size.width),
          _y(line.$2(points[i]), line.$3, size.height),
        );
        if (i == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      paths.add(path);
      // Close each series at the zero baseline. A separate shader keeps the
      // overlapping areas tied to their own line color.
      final area = Path.from(path)
        ..lineTo(_x(points.length - 1, points.length, size.width), baseline)
        ..lineTo(_x(0, points.length, size.width), baseline)
        ..close();
      final top = area.getBounds().top;
      if (top < baseline) {
        final opacity = line.$1 == BusinessTrendChart.ordersColor ? .11 : .22;
        canvas.drawPath(
          area,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                line.$1.withValues(alpha: opacity),
                line.$1.withValues(alpha: 0),
              ],
            ).createShader(Rect.fromLTRB(0, top, size.width, baseline)),
        );
      }
    }
    // Keep all strokes above every translucent fill, even when areas overlap.
    for (var seriesIndex = 0; seriesIndex < series.length; seriesIndex++) {
      final line = series[seriesIndex];
      canvas.drawPath(
        paths[seriesIndex],
        Paint()
          ..color = line.$1
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round,
      );
      if (selected != null || points.length == 1) {
        final index = selected ?? 0;
        final point = Offset(
          _x(index, points.length, size.width),
          _y(line.$2(points[index]), line.$3, size.height),
        );
        canvas.drawCircle(point, 5, Paint()..color = const Color(0xFF202623));
        canvas.drawCircle(point, 3.5, Paint()..color = line.$1);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BusinessTrendPainter old) =>
      points != old.points ||
      selected != old.selected ||
      moneyMax != old.moneyMax ||
      ordersMax != old.ordersMax ||
      hasOrders != old.hasOrders ||
      gridColor != old.gridColor ||
      reveal != old.reveal ||
      !listEquals(ticks, old.ticks);
}
