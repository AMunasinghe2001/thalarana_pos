import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/admin/presentation/reports/supplier_report_data.dart';

void main() {
  test(
    'supplier date presets and period arrows match report calendar periods',
    () {
      final today = DateTime.utc(2026, 12, 2);
      final month = supplierPresetRange(SupplierDatePreset.month, today)!;
      expect(month.start, DateTime.utc(2026, 12, 1));
      expect(month.end, DateTime.utc(2026, 12, 31));
      final previous = stepSupplierPresetRange(
        SupplierDatePreset.month,
        month,
        -1,
      );
      expect(previous.start, DateTime.utc(2026, 11, 1));
      expect(previous.end, DateTime.utc(2026, 11, 30));
      final week = supplierPresetRange(SupplierDatePreset.week, today)!;
      expect(week.start, DateTime.utc(2026, 11, 30));
      expect(week.end, DateTime.utc(2026, 12, 6));
      expect(supplierPresetRange(SupplierDatePreset.all, today), isNull);
    },
  );

  final snapshot = SupplierReportSnapshot.fromRows(
    today: DateTime.utc(2026, 12, 2),
    creditDays: 3,
    purchases: [
      {
        'id': 'p1',
        'purchase_number': 10,
        'supplier_id': 's1',
        'supplier_invoice': 'INV-10',
        'purchase_date': '2026-11-28',
        'total_amount': 300.0,
        'supplier': {'name': 'A Foods'},
        'payments': [
          {
            'id': 'pay1',
            'amount': 100.0,
            'payment_date': '2026-12-01',
            'payment_method': 'cash',
            'note': 'First payment',
          },
        ],
      },
      {
        'id': 'p2',
        'purchase_number': 11,
        'supplier_id': 's2',
        'supplier_invoice': 'INV-11',
        'purchase_date': '2026-12-01',
        'total_amount': 80.0,
        'supplier': {'name': 'B Foods'},
        'payments': [
          {
            'id': 'pay2',
            'amount': 80.0,
            'payment_date': '2026-12-02',
            'payment_method': 'bank_transfer',
            'note': 'Bank reference 123',
          },
        ],
      },
    ],
    returns: [
      {'purchase_id': 'p1', 'total_amount': 50.0},
    ],
    credits: [
      {'purchase_id': 'p1', 'amount': 25.0},
    ],
  );

  test('purchase totals reconcile paid, credits and current outstanding', () {
    final totals = supplierPurchaseTotals(snapshot.purchases);
    expect(totals.total, 38000);
    expect(totals.paid, 18000);
    expect(totals.adjustments, 7500);
    expect(totals.outstanding, 12500);
    expect(
      snapshot.purchases
          .singleWhere((row) => row.purchaseId == 'p2')
          .dueStatusLabel,
      'Paid',
    );
  });

  test('purchase and due date filters select different invoices', () {
    final day = DateTimeRange(
      start: DateTime.utc(2026, 12, 1),
      end: DateTime.utc(2026, 12, 1),
    );
    expect(
      filterSupplierPurchases(snapshot.purchases, range: day).single.purchaseId,
      'p2',
    );
    expect(
      filterSupplierPurchases(
        snapshot.purchases,
        range: day,
        field: SupplierDateField.due,
      ).single.purchaseId,
      'p1',
    );
  });

  test('payment date and supplier filters retain past payment details', () {
    final day = DateTimeRange(
      start: DateTime.utc(2026, 12, 1),
      end: DateTime.utc(2026, 12, 1),
    );
    final result = filterSupplierPayments(
      snapshot.payments,
      range: day,
      supplierId: 's1',
    );
    expect(result, hasLength(1));
    expect(result.single.amountCents, 10000);
    expect(result.single.method, 'cash');
    expect(result.single.note, 'First payment');
    expect(result.single.currentOutstandingCents, 12500);
  });
}
