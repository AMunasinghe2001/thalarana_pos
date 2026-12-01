class Category {
  const Category({required this.id, required this.name, this.iconKey = 'food'});
  final String id;
  final String name;
  final String iconKey;
  factory Category.fromJson(Map<String, dynamic> json) => Category(
    id: json['id'] as String,
    name: json['name'] as String,
    iconKey: json['icon_key'] as String? ?? 'food',
  );
}

class MenuItem {
  const MenuItem({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.price,
    this.defaultCost,
    this.partySurcharge = 0,
    this.stockQuantity,
    this.stockSourceItemId,
    this.stockSourceName,
    this.stockUnitsPerSale = 1,
    this.sourceStockQuantity,
    this.stockPriceBatches = const [],
    this.isAvailable = true,
    this.modifiers = const [],
  });
  final String id;
  final String categoryId;
  final String name;
  final double price;
  final double? defaultCost;
  final double partySurcharge;
  final bool isAvailable;

  /// Null means stock is not tracked; zero means sold out.
  final int? stockQuantity;
  final String? stockSourceItemId;
  final String? stockSourceName;
  final int stockUnitsPerSale;
  final int? sourceStockQuantity;
  final List<StockPriceBatch> stockPriceBatches;
  final List<ItemModifier> modifiers;
  bool get usesSharedStock => stockSourceItemId != null;
  bool get tracksStockDirectly => !usesSharedStock && stockQuantity != null;
  String? get effectiveStockSourceId => usesSharedStock
      ? stockSourceItemId
      : stockQuantity != null
      ? id
      : null;
  int? get availableBaseStock =>
      usesSharedStock ? sourceStockQuantity : stockQuantity;
  bool get isSoldOut => stockQuantity != null && stockQuantity! <= 0;
  bool get isLowStock =>
      stockQuantity != null && stockQuantity! > 0 && stockQuantity! <= 5;
  factory MenuItem.fromJson(Map<String, dynamic> json) {
    // Depending on the PostgREST relationship metadata/cache, a self-relation
    // can be returned either as an object or as a single-row list.
    final stockSource = _relationObject(json['stock_source']);
    final configuredUnits =
        (json['stock_units_per_sale'] as num?)?.toInt() ?? 1;
    final stockUnitsPerSale = configuredUnits > 0 ? configuredUnits : 1;
    final sourceStock = (stockSource?['stock_quantity'] as num?)?.toInt();

    return MenuItem(
      id: json['id'] as String,
      categoryId: json['category_id'] as String,
      name: json['name'] as String,
      price: (json['price'] as num).toDouble(),
      defaultCost: (json['default_cost'] as num?)?.toDouble(),
      partySurcharge: (json['party_surcharge'] as num?)?.toDouble() ?? 0,
      stockSourceItemId: json['stock_source_item_id'] as String?,
      stockSourceName: stockSource?['name'] as String?,
      stockUnitsPerSale: stockUnitsPerSale,
      sourceStockQuantity: sourceStock,
      stockPriceBatches: (json['stock_price_batches'] as List? ?? const [])
          .map(
            (batch) => StockPriceBatch.fromJson(
              Map<String, dynamic>.from(batch as Map),
            ),
          )
          .toList(growable: false),
      stockQuantity: json['stock_source_item_id'] != null
          ? (sourceStock ?? 0) ~/ stockUnitsPerSale
          : (json['stock_quantity'] as num?)?.toInt(),
      isAvailable: json['is_available'] as bool? ?? true,
    );
  }

  static Map<dynamic, dynamic>? _relationObject(Object? value) {
    if (value is Map) return value;
    if (value is List && value.isNotEmpty && value.first is Map) {
      return value.first as Map;
    }
    return null;
  }
}

class StockPriceBatch {
  const StockPriceBatch({
    required this.id,
    required this.sellingPrice,
    required this.remainingQuantity,
  });

  final String id;
  final double sellingPrice;
  final int remainingQuantity;

  factory StockPriceBatch.fromJson(Map<String, dynamic> json) =>
      StockPriceBatch(
        id: json['id'] as String,
        sellingPrice: (json['selling_price'] as num).toDouble(),
        remainingQuantity: (json['remaining_quantity'] as num).toInt(),
      );
}

/// An optional priced extra configured by an administrator for a menu item.
class ItemModifier {
  const ItemModifier({
    required this.id,
    required this.itemId,
    required this.name,
    required this.price,
    this.isAvailable = true,
  });
  final String id;
  final String itemId;
  final String name;
  final double price;
  final bool isAvailable;

  factory ItemModifier.fromJson(Map<String, dynamic> json) => ItemModifier(
    id: json['id'] as String,
    itemId: json['item_id'] as String,
    name: json['name'] as String,
    price: (json['price'] as num).toDouble(),
    isAvailable: json['is_available'] as bool? ?? true,
  );
}

class SelectedModifier {
  const SelectedModifier({required this.modifier, required this.quantity});
  final ItemModifier modifier;
  final int quantity;
  int get unitCents => (modifier.price * 100).round();
}

class MenuCatalog {
  const MenuCatalog({required this.categories, required this.items});

  final List<Category> categories;
  final List<MenuItem> items;
}
