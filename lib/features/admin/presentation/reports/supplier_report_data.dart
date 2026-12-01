import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../accounts/data/business_report.dart';
import '../supplier_due_alerts_panel.dart';

enum SupplierDateField { purchased, due, payment }

enum SupplierDatePreset { all, today, lastSeven, week, month, year, custom }

DateTimeRange? supplierPresetRange(SupplierDatePreset preset, DateTime anchor) {
  final day = BusinessDate.date(anchor);
  return switch (preset) {
    SupplierDatePreset.all => null,
    SupplierDatePreset.today => DateTimeRange(start: day, end: day),
    SupplierDatePreset.lastSeven => DateTimeRange(
      start: day.subtract(const Duration(days: 6)),
      end: day,
    ),
    SupplierDatePreset.week => DateTimeRange(
      start: day.subtract(Duration(days: day.weekday - 1)),
      end: day.add(Duration(days: 7 - day.weekday)),
    ),
    SupplierDatePreset.month => DateTimeRange(
      start: DateTime.utc(day.year, day.month),
      end: DateTime.utc(day.year, day.month + 1, 0),
    ),
    SupplierDatePreset.year => DateTimeRange(
      start: DateTime.utc(day.year),
      end: DateTime.utc(day.year, 12, 31),
    ),
    SupplierDatePreset.custom => null,
  };
}

DateTimeRange stepSupplierPresetRange(
  SupplierDatePreset preset,
  DateTimeRange current,
  int direction,
) {
  final anchor = switch (preset) {
    SupplierDatePreset.today => current.start.add(Duration(days: direction)),
    SupplierDatePreset.lastSeven => current.end.add(
      Duration(days: 7 * direction),
    ),
    SupplierDatePreset.week => current.start.add(Duration(days: 7 * direction)),
    SupplierDatePreset.month => DateTime.utc(
      current.start.year,
      current.start.month + direction,
    ),
    SupplierDatePreset.year => DateTime.utc(current.start.year + direction),
    _ => throw ArgumentError('This date preset cannot be stepped'),
  };
  return supplierPresetRange(preset, anchor)!;
}

class SupplierPaymentRecord {
  const SupplierPaymentRecord({
    required this.id,
    required this.supplierId,
    required this.supplierName,
    required this.purchaseNumber,
    required this.invoice,
    required this.paymentDate,
    required this.amountCents,
    required this.method,
    required this.note,
    required this.currentOutstandingCents,
  });

  final String id, supplierId, supplierName, invoice, method, note;
  final int purchaseNumber, amountCents, currentOutstandingCents;
  final DateTime paymentDate;
}

class SupplierReportSnapshot {
  const SupplierReportSnapshot(this.purchases, this.payments);
  final List<SupplierDueAlert> purchases;
  final List<SupplierPaymentRecord> payments;

  factory SupplierReportSnapshot.fromRows({
    required List<Map<String, dynamic>> purchases,
    required List<Map<String, dynamic>> returns,
    required List<Map<String, dynamic>> credits,
    required int creditDays,
    DateTime? today,
  }) {
    final dueRows = computeSupplierDueAlerts(
      purchases: purchases,
      directReturns: returns,
      appliedCredits: credits,
      creditDays: creditDays,
      today: today,
      includeSettled: true,
    );
    final byId = {for (final row in dueRows) row.purchaseId: row};
    final payments = <SupplierPaymentRecord>[];
    for (final purchase in purchases) {
      final due = byId[purchase['id']?.toString()];
      if (due == null) continue;
      for (final raw in purchase['payments'] as List? ?? const []) {
        final payment = raw as Map;
        final date = DateTime.tryParse(
          payment['payment_date']?.toString() ?? '',
        );
        if (date == null) continue;
        payments.add(
          SupplierPaymentRecord(
            id: payment['id']?.toString() ?? '',
            supplierId: due.supplierId,
            supplierName: due.supplierName,
            purchaseNumber: due.purchaseNumber,
            invoice: due.supplierInvoice,
            paymentDate: BusinessDate.date(date),
            amountCents: _cents(payment['amount']),
            method: payment['payment_method']?.toString() ?? '-',
            note: payment['note']?.toString() ?? '',
            currentOutstandingCents: due.outstandingCents,
          ),
        );
      }
    }
    return SupplierReportSnapshot(dueRows, payments);
  }
}

int _cents(Object? amount) => amount is num ? (amount * 100).round() : 0;

bool supplierDateMatches(DateTime date, DateTimeRange? range) {
  if (range == null) return true;
  final day = BusinessDate.date(date);
  return !day.isBefore(BusinessDate.date(range.start)) &&
      !day.isAfter(BusinessDate.date(range.end));
}

List<SupplierDueAlert> filterSupplierPurchases(
  Iterable<SupplierDueAlert> source, {
  DateTimeRange? range,
  SupplierDateField field = SupplierDateField.purchased,
  String? supplierId,
  bool newestFirst = true,
}) {
  final rows = source
      .where(
        (row) =>
            (supplierId == null || row.supplierId == supplierId) &&
            supplierDateMatches(
              field == SupplierDateField.due ? row.dueDate : row.purchaseDate,
              range,
            ),
      )
      .toList();
  rows.sort((a, b) {
    final aDate = field == SupplierDateField.due ? a.dueDate : a.purchaseDate;
    final bDate = field == SupplierDateField.due ? b.dueDate : b.purchaseDate;
    final order = aDate.compareTo(bDate);
    return order == 0
        ? b.purchaseNumber.compareTo(a.purchaseNumber)
        : (newestFirst ? -order : order);
  });
  return rows;
}

List<SupplierPaymentRecord> filterSupplierPayments(
  Iterable<SupplierPaymentRecord> source, {
  DateTimeRange? range,
  String? supplierId,
  bool newestFirst = true,
}) {
  final rows = source
      .where(
        (row) =>
            (supplierId == null || row.supplierId == supplierId) &&
            supplierDateMatches(row.paymentDate, range),
      )
      .toList();
  rows.sort((a, b) {
    final order = a.paymentDate.compareTo(b.paymentDate);
    return order == 0
        ? b.purchaseNumber.compareTo(a.purchaseNumber)
        : (newestFirst ? -order : order);
  });
  return rows;
}

typedef SupplierPurchaseTotals = ({
  int total,
  int paid,
  int adjustments,
  int outstanding,
});

SupplierPurchaseTotals supplierPurchaseTotals(Iterable<SupplierDueAlert> rows) {
  var total = 0, paid = 0, adjustments = 0, outstanding = 0;
  for (final row in rows) {
    total += row.totalCents;
    paid += row.paidCents;
    adjustments += row.adjustmentCents;
    outstanding += row.outstandingCents;
  }
  return (
    total: total,
    paid: paid,
    adjustments: adjustments,
    outstanding: outstanding,
  );
}

Future<SupplierReportSnapshot> fetchSupplierReportSnapshot({
  required SupabaseClient client,
  required int creditDays,
}) async {
  Future<List<Map<String, dynamic>>> pages(
    Future<List<Map<String, dynamic>>> Function(int, int) request,
  ) async {
    const size = 500;
    final all = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += size) {
      final batch = await request(offset, offset + size - 1);
      all.addAll(batch);
      if (batch.length < size) return all;
    }
  }

  final purchases = await pages(
    (start, end) async => client
        .from('supplier_purchases')
        .select(
          'id,purchase_number,supplier_id,supplier_invoice,purchase_date,total_amount,supplier:suppliers(name)',
        )
        .order('purchase_date', ascending: false)
        .order('id')
        .range(start, end),
  );
  final payments = await pages(
    (start, end) async => client
        .from('supplier_payments')
        .select('id,purchase_id,amount,payment_date,payment_method,note')
        .order('payment_date', ascending: false)
        .order('id')
        .range(start, end),
  );
  final returns = await pages(
    (start, end) async => client
        .from('supplier_returns')
        .select('id,purchase_id,total_amount')
        .not('purchase_id', 'is', null)
        .order('id')
        .range(start, end),
  );
  final credits = await pages(
    (start, end) async => client
        .from('supplier_return_credit_applications')
        .select('id,purchase_id,amount')
        .order('id')
        .range(start, end),
  );
  final paymentsByPurchase = <String, List<Map<String, dynamic>>>{};
  for (final payment in payments) {
    final purchaseId = payment['purchase_id']?.toString();
    if (purchaseId == null) continue;
    paymentsByPurchase.putIfAbsent(purchaseId, () => []).add(payment);
  }
  for (final purchase in purchases) {
    purchase['payments'] =
        paymentsByPurchase[purchase['id']?.toString()] ?? const [];
  }
  return SupplierReportSnapshot.fromRows(
    purchases: purchases,
    returns: returns,
    credits: credits,
    creditDays: creditDays,
  );
}
