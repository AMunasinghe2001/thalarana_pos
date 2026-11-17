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
    this.stockQuantity,
    this.isAvailable = true,
  });
  final String id;
  final String categoryId;
  final String name;
  final double price;
  final bool isAvailable;

  /// Null means stock is not tracked; zero means sold out.
  final int? stockQuantity;
  bool get isSoldOut => stockQuantity != null && stockQuantity! <= 0;
  bool get isLowStock =>
      stockQuantity != null && stockQuantity! > 0 && stockQuantity! <= 5;
  factory MenuItem.fromJson(Map<String, dynamic> json) => MenuItem(
    id: json['id'] as String,
    categoryId: json['category_id'] as String,
    name: json['name'] as String,
    price: (json['price'] as num).toDouble(),
    stockQuantity: (json['stock_quantity'] as num?)?.toInt(),
    isAvailable: json['is_available'] as bool? ?? true,
  );
}
