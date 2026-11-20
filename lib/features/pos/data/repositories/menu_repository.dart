import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/menu_models.dart';

class MenuRepository {
  MenuRepository(this._client);
  final SupabaseClient _client;

  Future<List<Category>> fetchCategories() async {
    final rows = await _client
        .from('categories')
        .select('id,name,icon_key')
        .order('name');
    return rows.map((row) => Category.fromJson(row)).toList();
  }

  Future<List<MenuItem>> fetchAvailableItems() async {
    final rows = await _client
        .from('items')
        .select('id,category_id,name,price,stock_quantity')
        .eq('is_available', true)
        .order('name');
    final modifierRows = await _client
        .from('item_modifiers')
        .select('id,item_id,name,price')
        .eq('is_available', true)
        .order('sort_order')
        .order('name');
    final modifiersByItem = <String, List<ItemModifier>>{};
    for (final row in modifierRows) {
      final modifier = ItemModifier.fromJson(row);
      modifiersByItem.putIfAbsent(modifier.itemId, () => []).add(modifier);
    }
    return rows.map((row) {
      final item = MenuItem.fromJson(row);
      return MenuItem(
        id: item.id,
        categoryId: item.categoryId,
        name: item.name,
        price: item.price,
        stockQuantity: item.stockQuantity,
        isAvailable: item.isAvailable,
        modifiers: List.unmodifiable(modifiersByItem[item.id] ?? const []),
      );
    }).toList();
  }
}
