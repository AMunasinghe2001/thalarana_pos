import 'dart:async';
import 'dart:io';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/data/app_data_sync.dart';
import '../models/menu_models.dart';
import 'offline_order_store.dart';

class CheckoutLine {
  const CheckoutLine({
    required this.itemId,
    required this.quantity,
    required this.unitPrice,
    this.stockBatchId,
    this.partySurcharge = 0,
    this.modifiers = const [],
  });
  final String itemId;
  final int quantity;
  final double unitPrice;
  final String? stockBatchId;
  final double partySurcharge;
  final List<SelectedModifier> modifiers;
  Map<String, dynamic> toJson() => {
    'item_id': itemId,
    'quantity': quantity,
    'unit_price': unitPrice,
    if (stockBatchId != null) 'stock_batch_id': stockBatchId,
    'party_surcharge': partySurcharge,
    'modifiers': modifiers
        .map((m) => {'modifier_id': m.modifier.id, 'quantity': m.quantity})
        .toList(),
  };
}

class SplitPayment {
  const SplitPayment(
    this.method,
    this.amountCents, {
    this.cashReceivedCents,
    this.reference = '',
  });
  final String method, reference;
  final int amountCents;
  final int? cashReceivedCents;
  Map<String, dynamic> toJson() => {
    'payment_method': method,
    'amount_cents': amountCents,
    if (cashReceivedCents != null) 'cash_received_cents': cashReceivedCents,
    if (reference.isNotEmpty) 'reference': reference,
  };
}

class OrderRepository {
  OrderRepository(this._client);
  final SupabaseClient _client;

  Future<int> checkoutSplit(
    List<CheckoutLine> lines,
    List<SplitPayment> payments, {
    required String orderType,
    int discountCents = 0,
    required String clientOrderId,
  }) async {
    final result = await _client.rpc(
      'checkout_order_with_split_payments',
      params: {
        'p_client_order_id': clientOrderId,
        'p_items': lines.map((line) => line.toJson()).toList(),
        'p_order_type': orderType,
        'p_discount_amount': discountCents / 100,
        'p_payments': payments.map((payment) => payment.toJson()).toList(),
      },
    );
    AppDataSync.changed({AppDataArea.orders, AppDataArea.menu});
    return (result as num).toInt();
  }

  Future<int> checkout(
    List<CheckoutLine> lines,
    String paymentMethod, {
    required String orderType,
    int discountCents = 0,
    int? cashReceivedCents,
    String? clientOrderId,
  }) async {
    final result = await _client.rpc(
      cashReceivedCents == null ? 'checkout_order' : 'checkout_order_with_cash',
      params: {
        'p_client_order_id': clientOrderId ?? const Uuid().v4(),
        'p_payment_method': paymentMethod,
        'p_order_type': orderType,
        'p_discount_amount': discountCents / 100,
        'p_items': lines.map((line) => line.toJson()).toList(),
        'p_cash_received_cents': ?cashReceivedCents,
      },
    );
    AppDataSync.changed({AppDataArea.orders, AppDataArea.menu});
    return (result as num).toInt();
  }

  Future<int> syncOfflineOrder(PendingOfflineOrder order) async {
    final result = await _client.rpc(
      order.cashReceivedCents == null
          ? 'checkout_order'
          : 'checkout_order_with_cash',
      params: {
        ...order.rpcPayload,
        if (order.cashReceivedCents != null)
          'p_cash_received_cents': order.cashReceivedCents,
      },
    );
    AppDataSync.changed({AppDataArea.orders, AppDataArea.menu});
    return (result as num).toInt();
  }

  Future<void> logAppliedDiscount({
    required int orderNumber,
    required int discountCents,
    required String reason,
    required String eventId,
  }) async {
    if (discountCents <= 0) return;
    final user = _client.auth.currentUser;
    await _client.rpc(
      'log_order_discount',
      params: {
        'p_order_number': orderNumber,
        'p_discount_cents': discountCents,
        'p_reason': reason.trim(),
        'p_event_id': eventId,
        'p_actor_role': 'admin',
        'p_actor_label': user?.email ?? user?.id ?? 'Local POS',
      },
    );
  }

  static bool isNetworkFailure(Object error) {
    if (error is PostgrestException || error is AuthException) return false;
    return error is SocketException ||
        error is TimeoutException ||
        error is HttpException ||
        error.runtimeType.toString() == 'ClientException' ||
        error.runtimeType.toString() == 'HandshakeException';
  }

  Future<int> correctIssuedOrder(
    String orderId,
    List<CheckoutLine> lines,
    String paymentMethod, {
    required String orderType,
    required int discountCents,
    int? cashReceivedCents,
  }) async {
    final result = await _client.rpc(
      'correct_issued_order_with_cash',
      params: {
        'p_order_id': orderId,
        'p_items': lines.map((line) => line.toJson()).toList(),
        'p_payment_method': paymentMethod,
        'p_order_type': orderType,
        'p_discount_amount': discountCents / 100,
        'p_cash_received_cents': cashReceivedCents,
      },
    );
    AppDataSync.changed({AppDataArea.orders, AppDataArea.menu});
    return (result as num).toInt();
  }
}
