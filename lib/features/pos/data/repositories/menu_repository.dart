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
    return rows.map((row) => MenuItem.fromJson(row)).toList();
  }
}
