import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/models/menu_models.dart';

enum OrderType { takeaway, dining, party }

class CartState {
  CartState({
    Map<String, ({MenuItem item, int quantity})> lines = const {},
    this.orderType = OrderType.takeaway,
  }) : lines = Map.unmodifiable(lines);
  final Map<String, ({MenuItem item, int quantity})> lines;
  final OrderType orderType;
  int get totalCents => lines.values.fold(
    0,
    (sum, v) => sum + (v.item.price * 100).round() * v.quantity,
  );
}

class CartCubit extends Cubit<CartState> {
  CartCubit() : super(CartState());

  void selectOrderType(OrderType type) =>
      emit(CartState(lines: state.lines, orderType: type));

  /// Returns false when cached stock prevents an increase. The server is authoritative.
  bool add(MenuItem item) {
    final quantity = (state.lines[item.id]?.quantity ?? 0) + 1;
    if (item.stockQuantity != null && quantity > item.stockQuantity!) {
      return false;
    }
    emit(
      CartState(
        lines: {...state.lines, item.id: (item: item, quantity: quantity)},
        orderType: state.orderType,
      ),
    );
    return true;
  }

  void decrease(String id) {
    final current = state.lines[id];
    if (current == null) return;
    if (current.quantity == 1) {
      remove(id);
      return;
    }
    emit(
      CartState(
        lines: {
          ...state.lines,
          id: (item: current.item, quantity: current.quantity - 1),
        },
        orderType: state.orderType,
      ),
    );
  }

  void remove(String id) {
    final lines = {...state.lines}..remove(id);
    emit(CartState(lines: lines, orderType: state.orderType));
  }

  void clear() => emit(CartState(orderType: state.orderType));
}
