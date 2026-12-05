import '../../../accounts/data/business_report.dart';

int shiftCents(Object? value) => (value as num?)?.toInt() ?? 0;

Map<String, String> cashierNamesFromRows(Iterable<dynamic> rows) => {
  for (final raw in rows)
    if (raw is Map &&
        raw['user_id'] != null &&
        (raw['display_name'] as String?)?.trim().isNotEmpty == true)
      raw['user_id'].toString(): (raw['display_name'] as String).trim(),
};

class ShiftReportRow {
  const ShiftReportRow(this.data, [this.breakdown, this.cashierName]);

  final Map<String, dynamic> data;
  final Map<String, dynamic>? breakdown;
  final String? cashierName;

  DateTime get openedAt => DateTime.parse(data['opened_at'] as String);
  DateTime? get closedAt => DateTime.tryParse('${data['closed_at'] ?? ''}');
  bool get autoClosed => data['auto_closed'] == true;
  bool get counted => closedAt != null && data['actual_cash_cents'] != null;
  String get status => closedAt == null
      ? 'Open'
      : autoClosed && !counted
      ? 'Auto-closed · uncounted'
      : counted
      ? 'Closed · counted'
      : 'Closed · uncounted';
  String get cashier {
    final name = cashierName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final id = (data['opened_by'] ?? '').toString();
    return id.isEmpty
        ? 'Unassigned'
        : id.length <= 8
        ? 'ID: $id'
        : 'ID: ${id.substring(0, 8)}';
  }

  int get opening => shiftCents(data['opening_cash_cents']);
  int get expected => shiftCents(
    data['expected_cash_cents'] ?? breakdown?['expected_cash_cents'],
  );
  int? get actual => counted ? shiftCents(data['actual_cash_cents']) : null;
  int? get variance => counted ? actual! - expected : null;
  int get cashSales => shiftCents(breakdown?['cash_sales_cents']);
  int get paidIn => shiftCents(breakdown?['paid_in_cents']);
  int get supplierOut => shiftCents(breakdown?['supplier_cash_out_cents']);
  int get expenseOut => shiftCents(breakdown?['expense_cash_out_cents']);
  int get paidOut => shiftCents(breakdown?['paid_out_cents']);
  int? get calculatedExpected => breakdown == null
      ? null
      : opening + cashSales + paidIn - supplierOut - expenseOut - paidOut;
  bool get hasBreakdown => breakdown != null;
}

class CashierSalesReportRow {
  CashierSalesReportRow.fromJson(Map<String, dynamic> row)
    : cashierId = row['cashier_id']?.toString(),
      orderCount = shiftCents(row['order_count']),
      grossSalesCents = shiftCents(row['gross_sales_cents']),
      discountCents = shiftCents(row['discount_cents']),
      netSalesCents = shiftCents(row['net_sales_cents']),
      cashCents = shiftCents(row['cash_cents']),
      cardCents = shiftCents(row['card_cents']),
      transferCents = shiftCents(row['transfer_cents']),
      lankaQrCents = shiftCents(row['lanka_qr_cents']),
      otherCents = shiftCents(row['other_cents']);

  final String? cashierId;
  final int orderCount;
  final int grossSalesCents, discountCents, netSalesCents;
  final int cashCents, cardCents, transferCents, lankaQrCents, otherCents;
}

class ShiftReportSummary {
  ShiftReportSummary(List<ShiftReportRow> rows)
    : totalShifts = rows.length,
      openShifts = rows.where((r) => r.closedAt == null).length,
      uncountedShifts = rows
          .where((r) => r.closedAt != null && !r.counted)
          .length,
      expectedAll = rows.fold(0, (sum, r) => sum + r.expected),
      expectedCounted = rows
          .where((r) => r.counted)
          .fold(0, (sum, r) => sum + r.expected),
      actualCounted = rows
          .where((r) => r.counted)
          .fold(0, (sum, r) => sum + r.actual!),
      varianceCounted = rows
          .where((r) => r.counted)
          .fold(0, (sum, r) => sum + r.variance!);

  final int totalShifts, openShifts, uncountedShifts;
  final int expectedAll, expectedCounted, actualCounted, varianceCounted;
}

List<ShiftReportRow> filterShiftReportRows(
  List<ShiftReportRow> rows,
  ReportRange range,
) => rows
    .where((row) {
      final date = BusinessDate.today(row.openedAt);
      return !date.isBefore(range.start) && !date.isAfter(range.end);
    })
    .toList(growable: false);
