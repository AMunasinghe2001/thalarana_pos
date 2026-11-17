import 'package:supabase_flutter/supabase_flutter.dart';

class CheckoutLine {
  const CheckoutLine({
    required this.itemId,
    required this.quantity,
    required this.unitPrice,
  });
  final String itemId;
  final int quantity;
  final double unitPrice;
  Map<String, dynamic> toJson() => {
    'item_id': itemId,
    'quantity': quantity,
    'unit_price': unitPrice,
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
    return (result as num).toInt();
  }
}
