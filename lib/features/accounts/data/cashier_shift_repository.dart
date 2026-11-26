import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/data/app_data_sync.dart';
import 'business_report.dart';

class CashierShift {
  const CashierShift({
    required this.id,
    required this.openedAt,
    required this.openingCents,
    required this.cashSalesCents,
    required this.supplierCashOutCents,
    required this.expenseCashOutCents,
    required this.paidInCents,
    required this.paidOutCents,
    required this.expectedCents,
    required this.orderCount,
    this.closedAt,
    this.actualCents,
    this.varianceCents,
    this.autoClosed = false,
  });

  final String id;
  final DateTime openedAt;
  final DateTime? closedAt;
  final int openingCents,
      cashSalesCents,
      supplierCashOutCents,
      expenseCashOutCents,
      paidInCents,
      paidOutCents,
      expectedCents,
      orderCount;
  final int? actualCents, varianceCents;
  final bool autoClosed;

  bool get isOpen => closedAt == null;
  bool needsDailyRollover(DateTime now) =>
      isOpen && BusinessDate.today(openedAt).isBefore(BusinessDate.today(now));

  factory CashierShift.fromJson(Map<String, dynamic> json) => CashierShift(
    id: json['id'] as String,
    openedAt: DateTime.parse(json['opened_at'] as String).toLocal(),
    closedAt: json['closed_at'] == null
        ? null
        : DateTime.parse(json['closed_at'] as String).toLocal(),
    openingCents: _int(json['opening_cash_cents']),
    cashSalesCents: _int(json['cash_sales_cents']),
    supplierCashOutCents: _int(json['supplier_cash_out_cents']),
    expenseCashOutCents: _int(json['expense_cash_out_cents']),
    paidInCents: _int(json['paid_in_cents']),
    paidOutCents: _int(json['paid_out_cents']),
    expectedCents: _int(json['expected_cash_cents']),
    orderCount: _int(json['cash_order_count']),
    actualCents: json['actual_cash_cents'] == null
        ? null
        : _int(json['actual_cash_cents']),
    varianceCents: json['variance_cents'] == null
        ? null
        : _int(json['variance_cents']),
    autoClosed: json['auto_closed'] == true,
  );

  static int _int(Object? value) => (value as num?)?.toInt() ?? 0;
}

class CashDrawerMovement {
  const CashDrawerMovement({
    required this.id,
    required this.shiftId,
    required this.type,
    required this.amountCents,
    required this.reason,
    required this.createdAt,
    this.financeEntryId,
  });

  final String id, shiftId, type, reason;
  final int amountCents;
  final DateTime createdAt;
  final String? financeEntryId;

  factory CashDrawerMovement.fromJson(Map<String, dynamic> json) =>
      CashDrawerMovement(
        id: json['id'] as String,
        shiftId: json['shift_id'] as String,
        type: json['movement_type'] as String,
        amountCents: (json['amount_cents'] as num).toInt(),
        reason: json['reason'] as String,
        createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
        financeEntryId: json['finance_entry_id'] as String?,
      );
}

class CashierShiftRepository {
  CashierShiftRepository(this.client);
  final SupabaseClient client;

  Future<CashierShift?> current() async {
    await client.rpc('rollover_cashier_shift');
    final data = await client.rpc('get_current_cashier_shift');
    if (data == null) return null;
    final shift = CashierShift.fromJson(Map<String, dynamic>.from(data as Map));
    if (shift.needsDailyRollover(DateTime.now())) {
      throw const DailyShiftRolloverRequired();
    }
    return shift;
  }

  Future<List<CashDrawerMovement>> movements({
    int limit = 50,
    ReportRange? range,
  }) async {
    final bounds = range == null ? null : _utcBounds(range);
    var query = client
        .from('cash_drawer_movements')
        .select(
          'id, shift_id, movement_type, amount_cents, reason, created_at, finance_entry_id',
        );
    if (bounds != null) {
      query = query.gte('created_at', bounds.$1).lt('created_at', bounds.$2);
    }
    final rows = await query
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .limit(limit);
    return rows.map(CashDrawerMovement.fromJson).toList();
  }

  Future<List<CashierShift>> recentShifts({
    int limit = 20,
    ReportRange? range,
  }) async {
    final bounds = range == null ? null : _utcBounds(range);
    var query = client
        .from('cashier_shifts')
        .select(
          'id, opened_at, closed_at, opening_cash_cents, '
          'expected_cash_cents, actual_cash_cents, variance_cents, auto_closed',
        );
    if (bounds != null) {
      query = query.gte('opened_at', bounds.$1).lt('opened_at', bounds.$2);
    }
    final rows = await query
        .order('opened_at', ascending: false)
        .order('id', ascending: false)
        .limit(limit);
    return rows.map(CashierShift.fromJson).toList();
  }

  /// Inclusive Sri Lanka business dates expressed as a half-open UTC range.
  static (String, String) _utcBounds(ReportRange range) {
    const offset = Duration(hours: 5, minutes: 30);
    final start = DateTime.utc(
      range.start.year,
      range.start.month,
      range.start.day,
    ).subtract(offset);
    final end = DateTime.utc(
      range.end.year,
      range.end.month,
      range.end.day + 1,
    ).subtract(offset);
    return (start.toIso8601String(), end.toIso8601String());
  }

  Future<void> open(int openingCashCents) async {
    await client.rpc(
      'open_cashier_shift',
      params: {'p_opening_cash_cents': openingCashCents},
    );
    AppDataSync.changed({AppDataArea.shifts});
  }

  Future<CashierShift> close(int actualCashCents) async {
    final data = await client.rpc(
      'close_cashier_shift',
      params: {'p_actual_cash_cents': actualCashCents},
    );
    AppDataSync.changed({AppDataArea.shifts, AppDataArea.accounts});
    return CashierShift.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<void> recordMovement({
    required String type,
    required int cents,
    required String reason,
    String? financeCategory,
    String? requestId,
  }) async {
    await client.rpc(
      'record_cash_drawer_transaction',
      params: {
        'p_movement_type': type,
        'p_amount_cents': cents,
        'p_reason': reason.trim(),
        'p_finance_category': financeCategory,
        'p_request_id': requestId ?? const Uuid().v4(),
      },
    );
    AppDataSync.changed({AppDataArea.shifts, AppDataArea.accounts});
  }
}

class DailyShiftRolloverRequired implements Exception {
  const DailyShiftRolloverRequired();
}

String shiftError(Object error) {
  if (error is DailyShiftRolloverRequired) {
    return 'Yesterday\'s shift is still open in Supabase. Apply '
        'supabase/cashier_shift_daily_rollover.sql, then refresh.';
  }
  if (error is PostgrestException) {
    if (error.code == 'PGRST202' &&
        error.message.contains('rollover_cashier_shift')) {
      return 'Daily shift rollover is missing. Apply '
          'supabase/cashier_shift_daily_rollover.sql in Supabase SQL Editor.';
    }
    if (error.code == 'PGRST202' ||
        error.code == '42P01' ||
        error.code == '42703') {
      return 'Shift setup is missing. Apply supabase/cashier_shifts.sql, cash_drawer_finance_link.sql and their development access scripts.';
    }
    if (error.code == '23505') {
      return error.message.contains('cashier_shifts_one_business_day_idx')
          ? 'A cash shift has already been opened for this Sri Lanka business day.'
          : 'A cashier shift is already open.';
    }
    if (error.code == '42501') {
      return 'Your account cannot access cashier shifts.';
    }
    return error.message;
  }
  return 'Could not confirm the shift. Check your connection and refresh before retrying.';
}
