import 'package:supabase_flutter/supabase_flutter.dart';
import '../../pos/data/models/menu_models.dart';

class InventoryRepository {
  InventoryRepository(this.client);
  final SupabaseClient client;

  Future<List<MenuItem>> fetchItems() async {
    final rows = await client
        .from('items')
        .select('id,category_id,name,price,stock_quantity,is_available')
        .order('name');
    return rows.map(MenuItem.fromJson).toList();
  }

  Future<void> createCategory(String name) async {
    await client
        .from('categories')
        .insert({'name': name.trim()})
        .select('id')
        .single();
  }

  Future<void> createItem({
    required String name,
    required String categoryId,
    required double price,
    int? stock,
  }) async {
    await client
        .from('items')
        .insert({
          'name': name.trim(),
          'category_id': categoryId,
          'price': price,
          'stock_quantity': stock,
          'is_available': true,
        })
        .select('id')
        .single();
  }

  Future<int> addStock(String itemId, int quantity) async {
    final result = await client.rpc(
      'add_item_stock',
      params: {'p_item_id': itemId, 'p_quantity': quantity},
    );
    return (result as num).toInt();
  }
}
