import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Local store that tracks orders which have been placed but not yet
/// physically handed over to the customer. This is a client-side-only list
/// (SharedPreferences) so there are no database migrations.
class PendingFulfillmentStore {
  static const _key = 'thalarana_pos.pending_fulfillment.v1';
  static Future<void> _writes = Future<void>.value();
  static Future<SharedPreferences>? _preferences;

  static Future<SharedPreferences> get _prefs =>
      _preferences ??= SharedPreferences.getInstance();

  /// All orders that haven't been handed to the customer yet, newest first.
  Future<List<PendingFulfillment>> pending() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw) as List;
    return decoded
        .map((row) => PendingFulfillment.fromJson(row as Map<String, dynamic>))
        .toList(growable: false);
  }

  /// Add an order to the pending-handover list.
  Future<void> add(PendingFulfillment order) => _serialize(() async {
    final orders = (await pending()).toList();
    // Don't add duplicates
    if (orders.any(
      (o) => o.orderNumber == order.orderNumber && o.batchId == order.batchId,
    )) {
      return;
    }
    orders.insert(0, order);
    await _save(orders);
  });

  /// Mark an order as fulfilled (handed to customer) by removing it.
  Future<void> markFulfilled(int orderNumber, {String? batchId}) =>
      _serialize(() async {
        final orders = (await pending())
            .where(
              (o) =>
                  o.orderNumber != orderNumber ||
                  (batchId != null && o.batchId != batchId),
            )
            .toList(growable: false);
        await _save(orders);
      });

  /// Remove orders older than [maxAge] (default 24 hours).
  Future<void> clearOld({Duration maxAge = const Duration(hours: 24)}) =>
      _serialize(() async {
        final cutoff = DateTime.now().toUtc().subtract(maxAge);
        final orders = (await pending())
            .where((o) => o.createdAt.isAfter(cutoff))
            .toList(growable: false);
        await _save(orders);
      });

  Future<void> _save(List<PendingFulfillment> orders) async {
    final prefs = await _prefs;
    await prefs.setString(
      _key,
      jsonEncode(orders.map((o) => o.toJson()).toList()),
    );
  }

  Future<void> _serialize(Future<void> Function() action) {
    final next = _writes.then((_) => action());
    _writes = next.catchError((Object _) {});
    return next;
  }
}

class PendingFulfillment {
  const PendingFulfillment({
    required this.orderNumber,
    required this.orderType,
    required this.totalCents,
    required this.createdAt,
    required this.itemSummary,
    this.batchId,
    this.isUpdate = false,
  });

  final int orderNumber;
  final String orderType;
  final int totalCents;
  final DateTime createdAt;

  /// Short summary of items, e.g. ["Mixed Fried Rice x1", "Chicken Koththu x2"]
  final List<String> itemSummary;
  final String? batchId;
  final bool isUpdate;

  String get displayNumber =>
      orderNumber < 0 ? 'LOCAL-${orderNumber.abs()}' : '#$orderNumber';

  factory PendingFulfillment.fromJson(Map<String, dynamic> json) =>
      PendingFulfillment(
        orderNumber: (json['order_number'] as num).toInt(),
        orderType: json['order_type'] as String,
        totalCents: (json['total_cents'] as num).toInt(),
        createdAt: DateTime.parse(json['created_at'] as String).toUtc(),
        itemSummary: List<String>.from(json['item_summary'] as List),
        batchId: json['batch_id'] as String?,
        isUpdate: json['is_update'] == true,
      );

  Map<String, dynamic> toJson() => {
    'order_number': orderNumber,
    'order_type': orderType,
    'total_cents': totalCents,
    'created_at': createdAt.toIso8601String(),
    'item_summary': itemSummary,
    if (batchId != null) 'batch_id': batchId,
    if (isUpdate) 'is_update': true,
  };
}
