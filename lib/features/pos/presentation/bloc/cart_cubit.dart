import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/models/menu_models.dart';

enum OrderType { takeaway, dining, party }

class CartState {
  CartState({
    Map<String, ({MenuItem item, int quantity})> lines = const {},
    this.orderType = OrderType.takeaway,
    this.discountCents = 0,
  }) : lines = Map.unmodifiable(lines);
  final Map<String, ({MenuItem item, int quantity})> lines;
  final OrderType orderType;
  final int discountCents;
  int get payableCents => totalCents - discountCents;
  int get totalCents => lines.values.fold(
    0,
    (sum, v) => sum + (v.item.price * 100).round() * v.quantity,
  );
}

class CartCubit extends Cubit<CartState> {
  CartCubit() : super(CartState());

  void selectOrderType(OrderType type) => emit(
    CartState(
      lines: state.lines,
      orderType: type,
      discountCents: state.discountCents,
    ),
  );

  bool setDiscount(int cents) {
    if (cents < 0 || cents > state.totalCents) return false;
    emit(
      CartState(
        lines: state.lines,
        orderType: state.orderType,
        discountCents: cents,
      ),
    );
    return true;
  }

  void _update(Map<String, ({MenuItem item, int quantity})> lines) {
    final subtotal = CartState(lines: lines).totalCents;
    emit(
      CartState(
        lines: lines,
        orderType: state.orderType,
        discountCents: state.discountCents.clamp(0, subtotal),
      ),
    );
  }

  /// Returns false when cached stock prevents an increase. The server is authoritative.
  bool add(MenuItem item) {
    final quantity = (state.lines[item.id]?.quantity ?? 0) + 1;
    if (item.stockQuantity != null && quantity > item.stockQuantity!) {
      return false;
    }
    _update({...state.lines, item.id: (item: item, quantity: quantity)});
    return true;
  }

  void decrease(String id) {
    final current = state.lines[id];
    if (current == null) return;
    if (current.quantity == 1) {
      remove(id);
      return;
    }
    _update({
      ...state.lines,
      id: (item: current.item, quantity: current.quantity - 1),
    });
  }

  void remove(String id) {
    final lines = {...state.lines}..remove(id);
    _update(lines);
  }

  void clear() => emit(CartState(orderType: state.orderType));
}
