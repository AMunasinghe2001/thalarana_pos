import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/models/menu_models.dart';

enum OrderType { takeaway, dining, party }

class CartLine {
  const CartLine({
    required this.item,
    required this.quantity,
    this.modifiers = const [],
    this.stockBatchId,
    this.baseUnitCents,
  });
  final MenuItem item;
  final int quantity;
  final List<SelectedModifier> modifiers;
  final String? stockBatchId;
  final int? baseUnitCents;
  int get unitCents => baseUnitCents ?? (item.price * 100).round();
  int unitCentsFor(OrderType type) =>
      unitCents +
      (type == OrderType.party ? (item.partySurcharge * 100).round() : 0);
  int get modifierTotalCents =>
      modifiers.fold(0, (sum, m) => sum + m.unitCents * m.quantity);
  int get subtotalCents => unitCents * quantity + modifierTotalCents;
  int subtotalCentsFor(OrderType type) =>
      unitCentsFor(type) * quantity + modifierTotalCents;
}

class CartState {
  CartState({
    Map<String, dynamic> lines = const {},
    this.orderType = OrderType.takeaway,
    this.discountCents = 0,
  }) : lines = Map.unmodifiable({
         for (final entry in lines.entries)
           entry.key: entry.value is CartLine
               ? entry.value as CartLine
               : CartLine(
                   item: entry.value.item as MenuItem,
                   quantity: entry.value.quantity as int,
                 ),
       });
  final Map<String, CartLine> lines;
  final OrderType orderType;
  final int discountCents;
  int get payableCents => totalCents - discountCents;
  int get totalCents =>
      lines.values.fold(0, (sum, v) => sum + v.subtotalCentsFor(orderType));
}

class CartCubit extends Cubit<CartState> {
  CartCubit() : super(CartState());
  final Map<String, int> _originalStockAllowance = {};

  void loadUnpaid(
    Map<String, CartLine> lines, {
    required OrderType orderType,
    required int discountCents,
  }) {
    _originalStockAllowance.clear();
    final subtotal = CartState(lines: lines, orderType: orderType).totalCents;
    emit(
      CartState(
        lines: lines,
        orderType: orderType,
        discountCents: discountCents.clamp(0, subtotal),
      ),
    );
  }

  /// A corrected receipt already deducted these quantities from live stock.
  /// The server restores them before reserving the replacement bill.
  void loadCorrection(
    Map<String, dynamic> lines, {
    required OrderType orderType,
    required int discountCents,
  }) {
    final normalized = CartState(lines: lines).lines;
    _originalStockAllowance
      ..clear()
      ..addAll(_stockUnitsBySource(normalized));
    final subtotal = CartState(
      lines: normalized,
      orderType: orderType,
    ).totalCents;
    emit(
      CartState(
        lines: normalized,
        orderType: orderType,
        discountCents: discountCents.clamp(0, subtotal),
      ),
    );
  }

  void refreshCorrectionMenu(List<MenuItem> currentItems) {
    final current = {for (final item in currentItems) item.id: item};
    final updatedLines = <String, CartLine>{};
    for (final entry in state.lines.entries) {
      final currentItem = current[entry.value.item.id];
      final item = currentItem ?? entry.value.item;
      final availableModifiers = {
        for (final modifier in item.modifiers) modifier.id: modifier,
      };
      final modifiers = entry.value.modifiers
          .map(
            (selected) => SelectedModifier(
              modifier:
                  availableModifiers[selected.modifier.id] ?? selected.modifier,
              quantity: selected.quantity,
            ),
          )
          .toList();
      updatedLines[_lineKey(
        item.id,
        modifiers,
        stockBatchId: entry.value.stockBatchId,
      )] = CartLine(
        item: item,
        quantity: entry.value.quantity,
        modifiers: modifiers,
        stockBatchId: entry.value.stockBatchId,
        baseUnitCents: entry.value.baseUnitCents,
      );
    }
    _update({...updatedLines});
  }

  void selectOrderType(OrderType type) => emit(
    CartState(
      lines: state.lines,
      orderType: type,
      discountCents: state.discountCents.clamp(
        0,
        CartState(lines: state.lines, orderType: type).totalCents,
      ),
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

  static Map<String, int> _stockUnitsBySource(Map<String, CartLine> lines) {
    final quantities = <String, int>{};
    for (final line in lines.values) {
      final sourceId = line.item.effectiveStockSourceId;
      if (sourceId == null) continue;
      final required = line.quantity * line.item.stockUnitsPerSale;
      quantities.update(
        sourceId,
        (value) => value + required,
        ifAbsent: () => required,
      );
    }
    return quantities;
  }

  void _update(Map<String, CartLine> lines) {
    final subtotal = CartState(
      lines: lines,
      orderType: state.orderType,
    ).totalCents;
    emit(
      CartState(
        lines: lines,
        orderType: state.orderType,
        discountCents: state.discountCents.clamp(0, subtotal),
      ),
    );
  }

  /// Returns false when cached stock prevents an increase. The server is authoritative.
  bool add(MenuItem item, {List<SelectedModifier> modifiers = const []}) {
    StockPriceBatch? selectedBatch;
    if (item.stockPriceBatches.isNotEmpty) {
      final usedByBatch = <String, int>{};
      for (final line in state.lines.values) {
        if (line.item.id != item.id || line.stockBatchId == null) continue;
        usedByBatch.update(
          line.stockBatchId!,
          (value) => value + line.quantity,
          ifAbsent: () => line.quantity,
        );
      }
      for (final batch in item.stockPriceBatches) {
        if ((usedByBatch[batch.id] ?? 0) < batch.remainingQuantity) {
          selectedBatch = batch;
          break;
        }
      }
      if (selectedBatch == null) return false;
    }
    final key = _lineKey(item.id, modifiers, stockBatchId: selectedBatch?.id);
    final quantity = (state.lines[key]?.quantity ?? 0) + 1;
    final sourceId = item.effectiveStockSourceId;
    if (sourceId != null) {
      final usedBaseUnits = _stockUnitsBySource(state.lines)[sourceId] ?? 0;
      final availableBaseUnits = item.availableBaseStock ?? 0;
      if (usedBaseUnits + item.stockUnitsPerSale >
          availableBaseUnits + (_originalStockAllowance[sourceId] ?? 0)) {
        return false;
      }
    }
    _update({
      ...state.lines,
      key: CartLine(
        item: item,
        quantity: quantity,
        modifiers: modifiers,
        stockBatchId: selectedBatch?.id,
        baseUnitCents: selectedBatch == null
            ? null
            : (selectedBatch.sellingPrice * 100).round(),
      ),
    });
    return true;
  }

  static String lineKey(
    String itemId,
    List<SelectedModifier> modifiers, {
    String? stockBatchId,
  }) => _lineKey(itemId, modifiers, stockBatchId: stockBatchId);
  static String _lineKey(
    String itemId,
    List<SelectedModifier> modifiers, {
    String? stockBatchId,
  }) {
    final itemKey = stockBatchId == null ? itemId : '$itemId@$stockBatchId';
    if (modifiers.isEmpty) return itemKey;
    final sorted = [...modifiers]
      ..sort((a, b) => a.modifier.id.compareTo(b.modifier.id));
    return '$itemKey|${sorted.map((m) => '${m.modifier.id}:${m.quantity}').join(',')}';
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
      id: CartLine(
        item: current.item,
        quantity: current.quantity - 1,
        modifiers: current.modifiers,
        stockBatchId: current.stockBatchId,
        baseUnitCents: current.baseUnitCents,
      ),
    });
  }

  /// Changes selected extra portions independently from the dish quantity.
  /// The line key includes the modifier quantities, so rebuild it after edits.
  bool changeModifierQuantity(String lineId, String modifierId, int delta) {
    final current = state.lines[lineId];
    if (current == null || delta == 0) return false;
    final index = current.modifiers.indexWhere(
      (selected) => selected.modifier.id == modifierId,
    );
    if (index < 0) return false;

    final selected = current.modifiers[index];
    final nextQuantity = selected.quantity + delta;
    if (nextQuantity < 0 || nextQuantity > 100) return false;

    final modifiers = [...current.modifiers];
    if (nextQuantity == 0) {
      modifiers.removeAt(index);
    } else {
      modifiers[index] = SelectedModifier(
        modifier: selected.modifier,
        quantity: nextQuantity,
      );
    }

    final lines = {...state.lines}..remove(lineId);
    var mergedQuantity = current.quantity;
    var mergedModifiers = modifiers;
    var nextKey = _lineKey(
      current.item.id,
      mergedModifiers,
      stockBatchId: current.stockBatchId,
    );
    while (lines.containsKey(nextKey)) {
      final collision = lines.remove(nextKey)!;
      mergedQuantity += collision.quantity;
      final quantities = {
        for (final modifier in mergedModifiers)
          modifier.modifier.id: modifier.quantity,
      };
      for (final modifier in collision.modifiers) {
        quantities.update(
          modifier.modifier.id,
          (quantity) => quantity + modifier.quantity,
          ifAbsent: () => modifier.quantity,
        );
      }
      final modifierById = {
        for (final modifier in [...mergedModifiers, ...collision.modifiers])
          modifier.modifier.id: modifier.modifier,
      };
      mergedModifiers = [
        for (final entry in quantities.entries)
          SelectedModifier(
            modifier: modifierById[entry.key]!,
            quantity: entry.value,
          ),
      ];
      nextKey = _lineKey(
        current.item.id,
        mergedModifiers,
        stockBatchId: current.stockBatchId,
      );
    }
    lines[nextKey] = CartLine(
      item: current.item,
      quantity: mergedQuantity,
      modifiers: mergedModifiers,
      stockBatchId: current.stockBatchId,
      baseUnitCents: current.baseUnitCents,
    );
    _update(lines);
    return true;
  }

  void remove(String id) {
    final lines = {...state.lines}..remove(id);
    _update(lines);
  }

  void clear() => emit(CartState(orderType: state.orderType));
}
