import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/data/app_data_sync.dart';
import '../../accounts/data/business_report.dart';

class PastOrder {
  PastOrder.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String,
      number = (row['order_number'] as num).toInt(),
      createdAt = DateTime.parse(row['created_at'] as String).toUtc(),
      type = row['order_type'] as String? ?? 'other',
      payment = row['payment_method'] as String? ?? 'other',
      totalCents = (row['total_cents'] as num).toInt(),
      discountCents = (row['discount_cents'] as num).toInt(),
      cashReceivedCents = (row['cash_received_cents'] as num?)?.toInt();
  final String id, type, payment;
  final DateTime createdAt;
  final int number, totalCents, discountCents;
  final int? cashReceivedCents;
  int? get changeCents =>
      cashReceivedCents == null ? null : cashReceivedCents! - totalCents;
  bool get isPendingSync => number < 0;
  String get displayNumber =>
      isPendingSync ? 'LOCAL-${number.abs()}' : '#$number';
}

class PastOrderLine {
  PastOrderLine.fromJson(Map<String, dynamic> row)
    : itemId = row['item_id'] as String?,
      name = row['name'] as String,
      quantity = (row['quantity'] as num).toInt(),
      unitCents = (row['unit_price_cents'] as num).toInt(),
      subtotalCents = (row['subtotal_cents'] as num).toInt(),
      nameIsSnapshot = row['name_is_snapshot'] as bool,
      modifiers = List.unmodifiable(
        ((row['modifiers'] as List?) ?? const []).map(
          (m) => ReceiptModifier.fromJson(m as Map<String, dynamic>),
        ),
      );
  final String name;
  final String? itemId;
  final int quantity, unitCents, subtotalCents;
  final bool nameIsSnapshot;
  final List<ReceiptModifier> modifiers;
  int get modifierUnitCents =>
      modifiers.fold(0, (sum, m) => sum + m.unitCents * m.quantity);
  // Older receipts stored extra quantity per dish. New receipts store total
  // extra portions independently from dish quantity.
  bool get modifiersArePerItem =>
      quantity > 1 &&
      subtotalCents == quantity * (unitCents + modifierUnitCents);
  int effectiveModifierQuantity(ReceiptModifier modifier) =>
      modifier.quantity * (modifiersArePerItem ? quantity : 1);
}

class ReceiptModifier {
  const ReceiptModifier({
    required this.id,
    required this.name,
    required this.quantity,
    required this.unitCents,
  });
  final String? id;
  final String name;
  final int quantity, unitCents;
  factory ReceiptModifier.fromJson(Map<String, dynamic> json) =>
      ReceiptModifier(
        id: json['modifier_id'] as String?,
        name: json['name'] as String? ?? 'Extra',
        quantity: (json['quantity'] as num).toInt(),
        unitCents: ((json['unit_price'] as num).toDouble() * 100).round(),
      );
}

class OrderReceipt {
  OrderReceipt.fromJson(Map<String, dynamic> row)
    : order = PastOrder.fromJson(row),
      lines = List.unmodifiable(
        (row['lines'] as List).map(
          (l) => PastOrderLine.fromJson(l as Map<String, dynamic>),
        ),
      );
  final PastOrder order;
  final List<PastOrderLine> lines;
  int get subtotalCents =>
      lines.fold(0, (sum, line) => sum + line.subtotalCents);
  bool get hasLegacyNames => lines.any((l) => !l.nameIsSnapshot);
  bool get canReprint =>
      lines.isNotEmpty &&
      order.discountCents >= 0 &&
      order.totalCents >= 0 &&
      (order.cashReceivedCents == null ||
          (order.payment == 'cash' &&
              order.cashReceivedCents! >= order.totalCents)) &&
      subtotalCents == order.totalCents + order.discountCents &&
      lines.every(
        (l) =>
            l.quantity > 0 &&
            l.unitCents >= 0 &&
            (l.subtotalCents ==
                    l.quantity * l.unitCents + l.modifierUnitCents ||
                l.subtotalCents ==
                    l.quantity * (l.unitCents + l.modifierUnitCents)) &&
            l.name != '[Item unavailable]',
      );
}

class HistoryFilter {
  const HistoryFilter({required this.range, this.search = '', this.type});
  final ReportRange range;
  final String search;
  final String? type;
}

class HistoryPage {
  HistoryPage.fromJson(Map<String, dynamic> data)
    : orders = List.unmodifiable(
        (data['orders'] as List).map(
          (r) => PastOrder.fromJson(r as Map<String, dynamic>),
        ),
      ),
      hasMore = data['has_more'] as bool;
  final List<PastOrder> orders;
  final bool hasMore;
}

class OrderHistoryRepository {
  OrderHistoryRepository(this.client);
  final SupabaseClient client;
  Future<HistoryPage> fetch(HistoryFilter filter, {PastOrder? before}) async {
    final data = await client.rpc(
      'get_order_history',
      params: {
        'p_start': BusinessDate.iso(filter.range.start),
        'p_end': BusinessDate.iso(filter.range.end),
        'p_search': filter.search.trim(),
        'p_type': filter.type,
        'p_limit': 25,
        if (before != null)
          'p_before_created_at': before.createdAt.toIso8601String(),
        if (before != null) 'p_before_id': before.id,
      },
    );
    return HistoryPage.fromJson(data as Map<String, dynamic>);
  }

  Future<OrderReceipt> receipt({String? id, int? number}) async {
    if ((id == null) == (number == null)) {
      throw ArgumentError('Supply an order ID or number');
    }
    final data = await client.rpc(
      'get_order_receipt',
      params: {'p_order_id': ?id, 'p_order_number': ?number},
    );
    return OrderReceipt.fromJson(data as Map<String, dynamic>);
  }

  Future<int> voidOrder({
    required String orderId,
    required String reason,
    required bool restockTrackedStock,
  }) async {
    final number = await client.rpc(
      'void_issued_order',
      params: {
        'p_order_id': orderId,
        'p_reason': reason.trim(),
        'p_restock_tracked_stock': restockTrackedStock,
      },
    );
    AppDataSync.changed({
      AppDataArea.orders,
      AppDataArea.accounts,
      AppDataArea.menu,
    });
    return (number as num).toInt();
  }
}

String historyError(Object error) {
  if (error is PostgrestException) {
    if (['PGRST202', '42703', '42P01'].contains(error.code)) {
      return 'Order history setup is missing. Apply the updated checkout_order.sql and order_history.sql in Supabase.';
    }
    if (error.code == '42501') {
      return 'Receipt read access is denied. Check Supabase orders/order_items SELECT policies.';
    }
    return error.message;
  }
  return 'Could not load order history. Check your connection and retry.';
}
