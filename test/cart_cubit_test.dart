import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/pos/data/models/menu_models.dart';
import 'package:thalarana_pos/features/pos/presentation/bloc/cart_cubit.dart';

void main() {
  test('shared stock JSON exposes sellable packet quantity', () {
    final packet = MenuItem.fromJson({
      'id': 'packet',
      'category_id': 'cigarettes',
      'name': 'Cigarette - Packet',
      'price': 3000,
      'stock_quantity': null,
      'stock_source_item_id': 'single',
      'stock_units_per_sale': 20,
      'stock_source': {'name': 'Cigarette - Single', 'stock_quantity': 45},
      'is_available': true,
    });
    expect(packet.stockQuantity, 2);
    expect(packet.sourceStockQuantity, 45);
    expect(packet.tracksStockDirectly, isFalse);
  });

  test('shared stock JSON accepts a PostgREST one-row relation list', () {
    final packet = MenuItem.fromJson({
      'id': 'packet',
      'category_id': 'cigarettes',
      'name': 'Cigarette - Packet',
      'price': 3000,
      'stock_quantity': null,
      'stock_source_item_id': 'single',
      'stock_units_per_sale': 20,
      'stock_source': [
        {'name': 'Cigarette - Single', 'stock_quantity': 45},
      ],
      'is_available': true,
    });

    expect(packet.stockSourceName, 'Cigarette - Single');
    expect(packet.stockQuantity, 2);
    expect(packet.sourceStockQuantity, 45);
  });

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

  test('packet and single sales share one base stock balance', () async {
    final cart = CartCubit();
    const single = MenuItem(
      id: 'cigarette-single',
      categoryId: 'cigarettes',
      name: 'Cigarette - Single',
      price: 160,
      stockQuantity: 25,
    );
    const packet = MenuItem(
      id: 'cigarette-packet',
      categoryId: 'cigarettes',
      name: 'Cigarette - Packet',
      price: 3000,
      stockQuantity: 1,
      stockSourceItemId: 'cigarette-single',
      stockSourceName: 'Cigarette - Single',
      stockUnitsPerSale: 20,
      sourceStockQuantity: 25,
    );

    expect(cart.add(packet), isTrue);
    for (var i = 0; i < 5; i++) {
      expect(cart.add(single), isTrue);
    }
    expect(cart.add(single), isFalse);
    expect(cart.add(packet), isFalse);
    await cart.close();
  });

  test('FIFO printed-price batches split one item into cart lines', () async {
    const drink = MenuItem(
      id: 'cola',
      categoryId: 'drinks',
      name: 'Cola',
      price: 200,
      stockQuantity: 5,
      stockPriceBatches: [
        StockPriceBatch(id: 'old', sellingPrice: 200, remainingQuantity: 2),
        StockPriceBatch(id: 'new', sellingPrice: 220, remainingQuantity: 3),
      ],
    );
    final cart = CartCubit();

    expect(cart.add(drink), isTrue);
    expect(cart.add(drink), isTrue);
    expect(cart.add(drink), isTrue);

    expect(cart.state.lines.length, 2);
    expect(cart.state.lines['cola@old']?.quantity, 2);
    expect(cart.state.lines['cola@old']?.unitCents, 20000);
    expect(cart.state.lines['cola@new']?.quantity, 1);
    expect(cart.state.lines['cola@new']?.unitCents, 22000);
    expect(cart.state.totalCents, 62000);
    await cart.close();
  });
}
