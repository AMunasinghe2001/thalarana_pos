import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/pos/data/models/menu_models.dart';
import 'package:thalarana_pos/features/pos/presentation/bloc/cart_cubit.dart';

void main() {
  test('discount cannot exceed subtotal and clamps after removal', () async {
    final cart = CartCubit();
    const item = MenuItem(
      id: 'rice',
      categoryId: 'food',
      name: 'Rice',
      price: 100,
    );
    cart.add(item);
    cart.add(item);
    expect(cart.setDiscount(-1), isFalse);
    expect(cart.setDiscount(20001), isFalse);
    expect(cart.setDiscount(15000), isTrue);
    expect(cart.state.payableCents, 5000);
    cart.selectOrderType(OrderType.dining);
    expect(cart.state.discountCents, 15000);
    cart.decrease(item.id);
    expect(cart.state.discountCents, 10000);
    expect(cart.state.payableCents, 0);
    cart.clear();
    expect(cart.state.discountCents, 0);
    await cart.close();
  });
  test(
    'tracked stock caps quantity and is reusable after removing a line',
    () async {
      final cart = CartCubit();
      const drink = MenuItem(
        id: 'drink',
        categoryId: 'beverages',
        name: 'Drink',
        price: 125.25,
        stockQuantity: 2,
      );
      expect(cart.add(drink), isTrue);
      expect(cart.add(drink), isTrue);
      expect(cart.add(drink), isFalse);
      expect(cart.state.totalCents, 25050);
      cart.decrease(drink.id);
      expect(cart.add(drink), isTrue);
      cart.remove(drink.id);
      expect(cart.state.lines, isEmpty);
      await cart.close();
    },
  );

  test(
    'sold out blocks additions while null stock remains untracked',
    () async {
      final cart = CartCubit();
      const soldOut = MenuItem(
        id: 'empty',
        categoryId: 'beverages',
        name: 'Empty',
        price: 10,
        stockQuantity: 0,
      );
      const rice = MenuItem(
        id: 'rice',
        categoryId: 'food',
        name: 'Rice',
        price: 10.10,
      );
      expect(cart.add(soldOut), isFalse);
      for (var i = 0; i < 20; i++) {
        expect(cart.add(rice), isTrue);
      }
      expect(cart.state.lines[rice.id]!.quantity, 20);
      expect(cart.state.totalCents, 20200);
      cart.selectOrderType(OrderType.party);
      expect(cart.state.lines[rice.id]!.quantity, 20);
      cart.clear();
      expect(cart.state.orderType, OrderType.party);
      expect(cart.state.lines, isEmpty);
      await cart.close();
    },
  );
}
