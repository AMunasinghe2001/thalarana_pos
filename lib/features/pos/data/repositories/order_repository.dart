import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/data/app_data_sync.dart';
import '../models/menu_models.dart';

class CheckoutLine {
  const CheckoutLine({
    required this.itemId,
    required this.quantity,
    required this.unitPrice,
    this.modifiers = const [],
  });
  final String itemId;
  final int quantity;
  final double unitPrice;
  final List<SelectedModifier> modifiers;
  Map<String, dynamic> toJson() => {
    'item_id': itemId,
    'quantity': quantity,
    'unit_price': unitPrice,
    'modifiers': modifiers
        .map((m) => {'modifier_id': m.modifier.id, 'quantity': m.quantity})
        .toList(),
  };
}

class OrderRepository {
  OrderRepository(this._client);
  final SupabaseClient _client;

  Future<int> checkout(
    List<CheckoutLine> lines,
    String paymentMethod, {
    required String orderType,
    int discountCents = 0,
  }) async {
    final result = await _client.rpc(
      'checkout_order',
      params: {
        'p_payment_method': paymentMethod,
        'p_order_type': orderType,
        'p_discount_amount': discountCents / 100,
        'p_items': lines.map((line) => line.toJson()).toList(),
      },
    );
    AppDataSync.changed({AppDataArea.orders, AppDataArea.menu});
    return (result as num).toInt();
  }

  Future<int> correctIssuedOrder(
    String orderId,
    List<CheckoutLine> lines,
    String paymentMethod, {
    required String orderType,
    required int discountCents,
  }) async {
    final result = await _client.rpc(
      'correct_issued_order',
      params: {
        'p_order_id': orderId,
        'p_items': lines.map((line) => line.toJson()).toList(),
        'p_payment_method': paymentMethod,
        'p_order_type': orderType,
        'p_discount_amount': discountCents / 100,
      },
    );
    AppDataSync.changed({AppDataArea.orders, AppDataArea.menu});
    return (result as num).toInt();
  }
}
