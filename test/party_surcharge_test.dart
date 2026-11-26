import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/pos/data/models/menu_models.dart';
import 'package:thalarana_pos/features/pos/data/repositories/offline_order_store.dart';
import 'package:thalarana_pos/features/pos/data/repositories/order_repository.dart';
import 'package:thalarana_pos/features/pos/presentation/bloc/cart_cubit.dart';

void main() {
  const cola = MenuItem(
    id: 'cola',
    categoryId: 'drinks',
    name: 'Cola',
    price: 200,
    partySurcharge: 50,
  );
  const soda = MenuItem(
    id: 'soda',
    categoryId: 'drinks',
    name: 'Soda',
    price: 300,
    partySurcharge: 45,
  );

  test('per-item surcharge applies only to party quantities', () {
    final lines = {
      cola.id: const CartLine(item: cola, quantity: 2),
      soda.id: const CartLine(item: soda, quantity: 1),
    };
    expect(
      CartState(lines: lines, orderType: OrderType.takeaway).totalCents,
      70000,
    );
    expect(
      CartState(lines: lines, orderType: OrderType.dining).totalCents,
      70000,
    );
    expect(
      CartState(lines: lines, orderType: OrderType.party).totalCents,
      84500,
    );
  });

  test('changing order type recalculates total and bounds discount', () {
    final cart = CartCubit();
    addTearDown(cart.close);
    cart.add(cola);
    expect(cart.state.totalCents, 20000);
    cart.selectOrderType(OrderType.party);
    expect(cart.state.totalCents, 25000);
    expect(cart.setDiscount(24000), isTrue);
    cart.selectOrderType(OrderType.takeaway);
    expect(cart.state.totalCents, 20000);
    expect(cart.state.discountCents, 20000);
    expect(cart.state.payableCents, 0);
  });

  test('offline receipt keeps party price while sync submits base price', () {
    final pending = PendingOfflineOrder.fromJson({
      'client_order_id': 'bill-1',
      'local_number': -1,
      'created_at': DateTime.utc(2026, 11, 26).toIso8601String(),
      'order_type': 'party',
      'payment_method': 'card',
      'discount_cents': 0,
      'total_cents': 25000,
      'items': [
        {
          'item_id': 'cola',
          'name': 'Cola',
          'quantity': 1,
          'unit_price_cents': 25000,
          'base_unit_price_cents': 20000,
          'party_surcharge_cents': 5000,
          'subtotal_cents': 25000,
          'modifiers': <dynamic>[],
        },
      ],
    });

    expect((pending.rpcPayload['p_items'] as List).single['unit_price'], 200);
    expect(
      (pending.rpcPayload['p_items'] as List).single['party_surcharge'],
      50,
    );
    expect(pending.receipt.lines.single.unitCents, 25000);
  });

  test(
    'online checkout sends the base price and configured party surcharge',
    () {
      final line = CheckoutLine(
        itemId: cola.id,
        quantity: 2,
        unitPrice: cola.price,
        partySurcharge: cola.partySurcharge,
      );
      expect(line.toJson()['unit_price'], 200);
      expect(line.toJson()['party_surcharge'], 50);
    },
  );
}
