import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/data/app_data_sync.dart';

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

  bool get isOpen => closedAt == null;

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
  );

  static int _int(Object? value) => (value as num?)?.toInt() ?? 0;
}

class CashierShiftRepository {
  CashierShiftRepository(this.client);
  final SupabaseClient client;

  Future<CashierShift?> current() async {
    final data = await client.rpc('get_current_cashier_shift');
    if (data == null) return null;
    return CashierShift.fromJson(Map<String, dynamic>.from(data as Map));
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
  }) async {
    await client.rpc(
      'record_cash_drawer_movement',
      params: {
        'p_movement_type': type,
        'p_amount_cents': cents,
        'p_reason': reason.trim(),
      },
    );
    AppDataSync.changed({AppDataArea.shifts});
  }
}

String shiftError(Object error) {
  if (error is PostgrestException) {
    if (error.code == 'PGRST202' ||
        error.code == '42P01' ||
        error.code == '42703') {
      return 'Shift setup is missing. Apply supabase/cashier_shifts.sql and its development access script.';
    }
    if (error.code == '23505') return 'A cashier shift is already open.';
    if (error.code == '42501') {
      return 'Your account cannot access cashier shifts.';
    }
    return error.message;
  }
  return 'Could not confirm the shift. Check your connection and refresh before retrying.';
}
