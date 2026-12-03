import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/admin/presentation/reports/cash_drawer_report_data.dart';

void main() {
  ShiftReportRow row({
    required String opened,
    String? closed,
    int opening = 0,
    int? expected,
    int? actual,
    bool autoClosed = false,
  }) => ShiftReportRow({
    'opened_at': opened,
    'closed_at': closed,
    'opening_cash_cents': opening,
    'expected_cash_cents': expected,
    'actual_cash_cents': actual,
    'auto_closed': autoClosed,
    'opened_by': '12345678-0000-0000-0000-000000000000',
  });

  test('open, auto-closed and counted shifts have distinct states', () {
    final open = row(opened: '2026-12-02T10:00:00+05:30', expected: 500);
    final auto = row(
      opened: '2026-12-01T10:00:00+05:30',
      closed: '2026-12-02T00:00:00+05:30',
      expected: -3950000,
      autoClosed: true,
    );
    final counted = row(
      opened: '2026-11-30T10:00:00+05:30',
      closed: '2026-11-30T19:00:00+05:30',
      expected: 10000,
      actual: 12000,
    );
    expect(open.status, 'Open');
    expect(auto.status, 'Auto-closed · uncounted');
    expect(auto.actual, isNull);
    expect(auto.expected, -3950000);
    expect(counted.status, 'Closed · counted');
    expect(counted.variance, 2000);
    expect(counted.cashier, 'ID: 12345678');
  });

  test('cashier display name wins; missing name uses the recorded ID', () {
    final names = cashierNamesFromRows([
      {'user_id': 'staff-1', 'display_name': '  Nimal Perera  '},
      {'user_id': 'staff-2', 'display_name': '   '},
    ]);
    expect(names, {'staff-1': 'Nimal Perera'});
    final named = ShiftReportRow(
      {'opened_at': '2026-12-02T10:00:00+05:30', 'opened_by': 'staff-1'},
      null,
      names['staff-1'],
    );
    expect(named.cashier, 'Nimal Perera');
    final unnamed = ShiftReportRow(
      {'opened_at': '2026-12-02T10:00:00+05:30', 'opened_by': 'staff-2'},
      null,
      names['staff-2'],
    );
    expect(unnamed.cashier, 'ID: staff-2');
    expect(
      ShiftReportRow({'opened_at': '2026-12-02T10:00:00+05:30'}).cashier,
      'Unassigned',
    );
  });

  test('negative expected cash is explained by reconciled components', () {
    final shift = ShiftReportRow(
      {
        'opened_at': '2026-12-01T10:00:00+05:30',
        'opening_cash_cents': 50000,
        'expected_cash_cents': -3950000,
      },
      {
        'cash_sales_cents': 50000,
        'paid_in_cents': 0,
        'supplier_cash_out_cents': 4000000,
        'expense_cash_out_cents': 50000,
        'paid_out_cents': 0,
      },
    );
    expect(shift.calculatedExpected, -3950000);
  });

  test('totals exclude uncounted shifts from actual and variance', () {
    final rows = [
      row(
        opened: '2026-11-30T10:00:00+05:30',
        closed: '2026-11-30T19:00:00+05:30',
        expected: 10000,
        actual: 12000,
      ),
      row(
        opened: '2026-11-29T10:00:00+05:30',
        closed: '2026-11-30T00:00:00+05:30',
        expected: -5000,
        autoClosed: true,
      ),
      row(opened: '2026-12-02T10:00:00+05:30', expected: 500),
    ];
    final summary = ShiftReportSummary(rows);
    expect(summary.expectedAll, 5500);
    expect(summary.expectedCounted, 10000);
    expect(summary.actualCounted, 12000);
    expect(summary.varianceCounted, 2000);
    expect(summary.openShifts, 1);
    expect(summary.uncountedShifts, 1);
    final month = filterShiftReportRows(
      rows,
      ReportRange(DateTime.utc(2026, 11, 1), DateTime.utc(2026, 11, 30)),
    );
    expect(month.length, 2);
  });
}
