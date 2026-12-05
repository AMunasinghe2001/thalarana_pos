enum ReportPeriod { day, week, month, year, custom }

/// Calendar dates in Asia/Colombo, independent of the device timezone.
abstract final class BusinessDate {
  /// Browsing is separate from selecting a business date.
  static DateTime get calendarEnd => DateTime.utc(today().year + 10, 12, 31);
  static bool selectableRangeDay(
    DateTime day,
    DateTime? start,
    DateTime? end,
  ) => !date(day).isAfter(today());

  static DateTime today([DateTime? instant]) {
    final local = (instant ?? DateTime.now()).toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    return DateTime.utc(local.year, local.month, local.day);
  }

  static DateTime date(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);
  static String iso(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

class ReportRange {
  ReportRange(DateTime start, DateTime end)
    : start = BusinessDate.date(start),
      end = BusinessDate.date(end) {
    if (this.end.isBefore(this.start) ||
        this.end.difference(this.start).inDays > 3660) {
      throw ArgumentError('Invalid report range');
    }
  }
  final DateTime start, end;
  String get bucket => start == end
      ? 'hour'
      : end.difference(start).inDays > 62
      ? 'month'
      : 'day';
  factory ReportRange.forPeriod(ReportPeriod period, DateTime anchor) {
    final day = BusinessDate.date(anchor);
    return switch (period) {
      ReportPeriod.day => ReportRange(day, day),
      ReportPeriod.week => ReportRange(
        day.subtract(Duration(days: day.weekday - 1)),
        day.add(Duration(days: 7 - day.weekday)),
      ),
      ReportPeriod.month => ReportRange(
        DateTime.utc(day.year, day.month),
        DateTime.utc(day.year, day.month + 1, 0),
      ),
      ReportPeriod.year => ReportRange(
        DateTime.utc(day.year),
        DateTime.utc(day.year, 12, 31),
      ),
      ReportPeriod.custom => ReportRange(day, day),
    };
  }
}

int? parseMoneyCents(String value) {
  final text = value.trim();
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text)) return null;
  final parts = text.split('.');
  final whole = int.tryParse(parts[0]);
  if (whole == null || whole > 9999999999) return null;
  return whole * 100 +
      (parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0')));
}

String money(int cents) =>
    '${cents < 0 ? '-' : ''}Rs. ${(cents.abs() ~/ 100)}.${(cents.abs() % 100).toString().padLeft(2, '0')}';

class FinanceEntry {
  FinanceEntry.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String,
      date = DateTime.parse(row['entry_date'] as String),
      type = row['entry_type'] as String,
      amountCents = (row['amount_cents'] as num).toInt(),
      category = row['category'] as String,
      note = row['note'] as String,
      voided = row['voided_at'] != null;
  final String id, type, category, note;
  final DateTime date;
  final int amountCents;
  final bool voided;
}

class ReportBreakdown {
  ReportBreakdown.fromJson(Map<String, dynamic> row)
    : label = row['label'] as String? ?? 'Other',
      count = (row['count'] as num).toInt(),
      amountCents = (row['amount_cents'] as num).toInt();
  final String label;
  final int count, amountCents;
}

class ProductSales {
  ProductSales.fromJson(Map<String, dynamic> row)
    : name = row['item_name'] as String,
      quantity = (row['quantity_sold'] as num).toInt(),
      amountCents = (row['amount_cents'] as num).toInt();
  final String name;
  final int quantity, amountCents;
}

class ProductProfitabilityRow {
  ProductProfitabilityRow.fromJson(Map<String, dynamic> row)
    : label = row['label'] as String? ?? 'Uncategorized',
      quantitySold = (row['quantity_sold'] as num).toInt(),
      grossSalesCents = (row['gross_sales_cents'] as num).toInt(),
      discountCents = (row['discount_cents'] as num).toInt(),
      netSalesCents = (row['net_sales_cents'] as num).toInt(),
      knownCostCents = (row['known_cost_cents'] as num).toInt(),
      unknownLines = (row['unknown_lines'] as num).toInt(),
      grossProfitCents = (row['gross_profit_cents'] as num?)?.toInt();

  final String label;
  final int quantitySold;
  final int grossSalesCents, discountCents, netSalesCents, knownCostCents;
  final int unknownLines;
  final int? grossProfitCents;
}

class RealizedProfitSummary {
  RealizedProfitSummary.fromJson(Map<String, dynamic> row)
    : netSalesCents = ((row['net_sales'] as num) * 100).round(),
      knownCostCents = ((row['known_cost'] as num) * 100).round(),
      unknownLines = (row['unknown_lines'] as num).toInt(),
      profitCents = row['realized_profit'] == null
          ? null
          : ((row['realized_profit'] as num) * 100).round();

  final int netSalesCents, knownCostCents, unknownLines;
  final int? profitCents;
}

class TrendPoint {
  TrendPoint.fromJson(Map<String, dynamic> row)
    : date = DateTime.parse(row['date'] as String),
      sales = (row['sales_cents'] as num).toInt(),
      income = (row['income_cents'] as num).toInt(),
      expense = (row['expense_cents'] as num).toInt(),
      orderCount = (row['order_count'] as num?)?.toInt();
  final DateTime date;
  final int sales, income, expense;

  /// Null means the reporting service has not supplied per-period counts.
  final int? orderCount;
  int get net => sales + income - expense;
}

class BusinessReport {
  BusinessReport.fromJson(Map<String, dynamic> row)
    : sales = (row['sales_cents'] as num).toInt(),
      discount = (row['discount_cents'] as num).toInt(),
      income = (row['income_cents'] as num).toInt(),
      expense = (row['expense_cents'] as num).toInt(),
      orderCount = (row['order_count'] as num).toInt(),
      entryCount = (row['entry_count'] as num).toInt(),
      entries = (row['entries'] as List)
          .map((e) => FinanceEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
      orderTypes = (row['order_types'] as List)
          .map((e) => ReportBreakdown.fromJson(e as Map<String, dynamic>))
          .toList(),
      payments = (row['payments'] as List)
          .map((e) => ReportBreakdown.fromJson(e as Map<String, dynamic>))
          .toList(),
      incomes = ((row['incomes'] as List?) ?? const [])
          .map((e) => ReportBreakdown.fromJson(e as Map<String, dynamic>))
          .toList(),
      expenses = ((row['expenses'] as List?) ?? const [])
          .map((e) => ReportBreakdown.fromJson(e as Map<String, dynamic>))
          .toList(),
      trend = (row['trend'] as List)
          .map((e) => TrendPoint.fromJson(e as Map<String, dynamic>))
          .toList();
  final int sales, discount, income, expense, orderCount, entryCount;

  /// Completed order totals already have discounts deducted.
  int get grossSalesBeforeDiscount => sales + discount;
  int get net => sales + income - expense;
  int get averageBill => orderCount == 0 ? 0 : (sales / orderCount).round();
  final List<FinanceEntry> entries;
  final List<ReportBreakdown> orderTypes, payments, incomes, expenses;
  final List<TrendPoint> trend;
}
