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
    this.partySurcharge = 0,
    this.stockQuantity,
    this.isAvailable = true,
    this.modifiers = const [],
  });
  final String id;
  final String categoryId;
  final String name;
  final double price;
  final double partySurcharge;
  final bool isAvailable;

  /// Null means stock is not tracked; zero means sold out.
  final int? stockQuantity;
  final List<ItemModifier> modifiers;
  bool get isSoldOut => stockQuantity != null && stockQuantity! <= 0;
  bool get isLowStock =>
      stockQuantity != null && stockQuantity! > 0 && stockQuantity! <= 5;
  factory MenuItem.fromJson(Map<String, dynamic> json) => MenuItem(
    id: json['id'] as String,
    categoryId: json['category_id'] as String,
    name: json['name'] as String,
    price: (json['price'] as num).toDouble(),
    partySurcharge: (json['party_surcharge'] as num?)?.toDouble() ?? 0,
    stockQuantity: (json['stock_quantity'] as num?)?.toInt(),
    isAvailable: json['is_available'] as bool? ?? true,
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
