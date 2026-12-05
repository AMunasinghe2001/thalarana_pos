import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../orders/data/order_history_repository.dart';

/// Durable, single-device outbox for completed bills created without a server.
/// Each bill keeps a stable client UUID so the server RPC can safely retry it.
class OfflineOrderStore {
  static const _key = 'thalarana_pos.pending_orders.v1';
  static Future<void> _writes = Future<void>.value();
  static Future<SharedPreferences>? _preferences;

  static Future<SharedPreferences> get _prefs =>
      _preferences ??= SharedPreferences.getInstance();

  Future<List<PendingOfflineOrder>> pending() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw) as List;
    return decoded
        .map((row) => PendingOfflineOrder.fromJson(row as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<PendingOfflineOrder> enqueue(Map<String, dynamic> order) async {
    late PendingOfflineOrder result;
    await _serialize(() async {
      final orders = (await pending()).toList();
      final index = orders.indexWhere(
        (entry) => entry.clientOrderId == order['client_order_id'],
      );
      if (index >= 0) {
        result = orders[index];
      } else {
        result = PendingOfflineOrder.fromJson(order);
        orders.add(result);
        await _save(orders);
      }
    });
    return result;
  }

  Future<void> remove(String clientOrderId) => _serialize(() async {
    final orders = (await pending())
        .where((entry) => entry.clientOrderId != clientOrderId)
        .toList(growable: false);
    await _save(orders);
  });

  Future<void> recordFailure(String clientOrderId, Object error) =>
      _serialize(() async {
        final orders = (await pending())
            .map((entry) {
              if (entry.clientOrderId != clientOrderId) return entry;
              return entry.copyWith(
                attempts: entry.attempts + 1,
                lastError: error.toString(),
              );
            })
            .toList(growable: false);
        await _save(orders);
      });

  Future<void> _save(List<PendingOfflineOrder> orders) async {
    final prefs = await _prefs;
    await prefs.setString(
      _key,
      jsonEncode(orders.map((entry) => entry.toJson()).toList()),
    );
  }

  Future<void> _serialize(Future<void> Function() action) {
    final next = _writes.then((_) => action());
    _writes = next.catchError((Object _) {});
    return next;
  }
}

class PendingOfflineOrder {
  const PendingOfflineOrder({
    required this.clientOrderId,
    required this.localNumber,
    required this.createdAt,
    required this.orderType,
    required this.paymentMethod,
    required this.discountCents,
    this.discountReason = '',
    this.discountEventId = '',
    required this.totalCents,
    this.cashReceivedCents,
    required this.items,
    this.attempts = 0,
    this.lastError = '',
  });

  final String clientOrderId;
  final int localNumber;
  final DateTime createdAt;
  final String orderType, paymentMethod;
  final int discountCents, totalCents, attempts;
  final String discountReason, discountEventId;
  final int? cashReceivedCents;
  final String lastError;
  final List<Map<String, dynamic>> items;

  factory PendingOfflineOrder.fromJson(Map<String, dynamic> json) =>
      PendingOfflineOrder(
        clientOrderId: json['client_order_id'] as String,
        localNumber: (json['local_number'] as num).toInt(),
        createdAt: DateTime.parse(json['created_at'] as String).toUtc(),
        orderType: json['order_type'] as String,
        paymentMethod: json['payment_method'] as String,
        discountCents: (json['discount_cents'] as num).toInt(),
        discountReason: json['discount_reason'] as String? ?? '',
        discountEventId: json['discount_event_id'] as String? ?? '',
        totalCents: (json['total_cents'] as num).toInt(),
        cashReceivedCents: (json['cash_received_cents'] as num?)?.toInt(),
        items: List.unmodifiable(
          (json['items'] as List).map(
            (row) => Map<String, dynamic>.from(row as Map),
          ),
        ),
        attempts: (json['attempts'] as num?)?.toInt() ?? 0,
        lastError: json['last_error'] as String? ?? '',
      );

  PendingOfflineOrder copyWith({int? attempts, String? lastError}) =>
      PendingOfflineOrder(
        clientOrderId: clientOrderId,
        localNumber: localNumber,
        createdAt: createdAt,
        orderType: orderType,
        paymentMethod: paymentMethod,
        discountCents: discountCents,
        discountReason: discountReason,
        discountEventId: discountEventId,
        totalCents: totalCents,
        cashReceivedCents: cashReceivedCents,
        items: items,
        attempts: attempts ?? this.attempts,
        lastError: lastError ?? this.lastError,
      );

  Map<String, dynamic> toJson() => {
    'client_order_id': clientOrderId,
    'local_number': localNumber,
    'created_at': createdAt.toIso8601String(),
    'order_type': orderType,
    'payment_method': paymentMethod,
    'discount_cents': discountCents,
    'discount_reason': discountReason,
    'discount_event_id': discountEventId,
    'total_cents': totalCents,
    'cash_received_cents': cashReceivedCents,
    'items': items,
    'attempts': attempts,
    'last_error': lastError,
  };

  String get localLabel => 'LOCAL-${localNumber.abs()}';

  Map<String, dynamic> get rpcPayload => {
    'p_client_order_id': clientOrderId,
    'p_payment_method': paymentMethod,
    'p_order_type': orderType,
    'p_discount_amount': discountCents / 100,
    'p_items': items
        .map(
          (line) => {
            'item_id': line['item_id'],
            if (line['stock_batch_id'] != null)
              'stock_batch_id': line['stock_batch_id'],
            'quantity': line['quantity'],
            'unit_price':
                ((line['base_unit_price_cents'] ?? line['unit_price_cents'])
                        as num)
                    .toInt() /
                100,
            if (line['party_surcharge_cents'] != null)
              'party_surcharge':
                  (line['party_surcharge_cents'] as num).toInt() / 100,
            'modifiers': (line['modifiers'] as List)
                .map(
                  (modifier) => {
                    'modifier_id': modifier['modifier_id'],
                    'quantity': modifier['quantity'],
                  },
                )
                .toList(),
          },
        )
        .toList(),
  };

  OrderReceipt get receipt {
    final subtotalCents = totalCents + discountCents;
    return OrderReceipt.fromJson({
      'id': clientOrderId,
      'order_number': localNumber,
      'created_at': createdAt.toIso8601String(),
      'order_type': orderType,
      'payment_method': paymentMethod,
      'total_cents': totalCents,
      'cash_received_cents': cashReceivedCents,
      'discount_cents': discountCents,
      'sync_status': 'pending',
      'lines': items.map((line) {
        final unitCents = (line['unit_price_cents'] as num).toInt();
        final quantity = (line['quantity'] as num).toInt();
        final modifiers = (line['modifiers'] as List)
            .map(
              (entry) => {
                'modifier_id': entry['modifier_id'],
                'name': entry['name'],
                'quantity': entry['quantity'],
                'unit_price': (entry['unit_price_cents'] as num).toInt() / 100,
              },
            )
            .toList();
        return {
          'item_id': line['item_id'],
          'name': line['name'],
          'quantity': quantity,
          'unit_price_cents': unitCents,
          'subtotal_cents': (line['subtotal_cents'] as num).toInt(),
          'name_is_snapshot': true,
          'modifiers': modifiers,
        };
      }).toList(),
      'subtotal_cents': subtotalCents,
    });
  }
}
