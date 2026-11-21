import 'dart:convert';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/menu_models.dart';

class MenuRepository {
  MenuRepository(this._client);
  final SupabaseClient _client;
  static const _categoriesKey = 'thalarana_pos.menu_categories.v1';
  static const _itemsKey = 'thalarana_pos.menu_items.v1';
  bool _categoriesFromCache = false;
  bool _itemsFromCache = false;
  bool get wasLastCatalogCached => _categoriesFromCache || _itemsFromCache;

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<List<Category>> fetchCategories() async {
    try {
      final rows = await _client
          .from('categories')
          .select('id,name,icon_key')
          .order('name');
      _categoriesFromCache = false;
      final prefs = await _prefs;
      await prefs.setString(_categoriesKey, jsonEncode(rows));
      return rows.map((row) => Category.fromJson(row)).toList();
    } catch (error) {
      final prefs = await _prefs;
      final rows = prefs.getString(_categoriesKey);
      if (rows == null) rethrow;
      _categoriesFromCache = true;
      return (jsonDecode(rows) as List)
          .map(
            (row) => Category.fromJson(Map<String, dynamic>.from(row as Map)),
          )
          .toList(growable: false);
    }
  }

  Future<List<MenuItem>> fetchAvailableItems() async {
    try {
      final rows = await _client
          .from('items')
          .select('id,category_id,name,price,stock_quantity,is_available')
          .eq('is_available', true)
          .order('name');
      final modifierRows = await _client
          .from('item_modifiers')
          .select('id,item_id,name,price,is_available')
          .eq('is_available', true)
          .order('sort_order')
          .order('name');
      final modifiersByItem = <String, List<Map<String, dynamic>>>{};
      for (final row in modifierRows) {
        modifiersByItem
            .putIfAbsent(row['item_id'] as String, () => [])
            .add(Map<String, dynamic>.from(row));
      }
      final serialized = rows
          .map(
            (row) => {
              ...Map<String, dynamic>.from(row),
              'modifiers': modifiersByItem[row['id']] ?? const [],
            },
          )
          .toList(growable: false);
      _itemsFromCache = false;
      await (await _prefs).setString(_itemsKey, jsonEncode(serialized));
      return _decodeItems(serialized);
    } catch (error) {
      final prefs = await _prefs;
      final rows = prefs.getString(_itemsKey);
      if (rows == null) rethrow;
      _itemsFromCache = true;
      return _decodeItems(jsonDecode(rows) as List);
    }
  }

  List<MenuItem> _decodeItems(List<dynamic> rows) => rows
      .map((raw) {
        final row = Map<String, dynamic>.from(raw as Map);
        final item = MenuItem.fromJson(row);
        final modifiers = (row['modifiers'] as List? ?? const [])
            .map(
              (modifier) => ItemModifier.fromJson(
                Map<String, dynamic>.from(modifier as Map),
              ),
            )
            .toList(growable: false);
        return MenuItem(
          id: item.id,
          categoryId: item.categoryId,
          name: item.name,
          price: item.price,
          stockQuantity: item.stockQuantity,
          isAvailable: item.isAvailable,
          modifiers: List.unmodifiable(modifiers),
        );
      })
      .toList(growable: false);
}
