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

  Future<MenuCatalog?> readCachedCatalog() async {
    try {
      final prefs = await _prefs;
      final categoriesJson = prefs.getString(_categoriesKey);
      final itemsJson = prefs.getString(_itemsKey);
      if (categoriesJson == null && itemsJson == null) return null;

      final categories = categoriesJson == null
          ? <Category>[]
          : (jsonDecode(categoriesJson) as List)
                .map(
                  (row) =>
                      Category.fromJson(Map<String, dynamic>.from(row as Map)),
                )
                .toList(growable: false);
      final items = itemsJson == null
          ? <MenuItem>[]
          : _decodeItems(jsonDecode(itemsJson) as List);
      return MenuCatalog(categories: categories, items: items);
    } catch (_) {
      return null;
    }
  }

  Future<MenuCatalog> refreshCatalog() async {
    final values = await Future.wait<dynamic>([
      _client.from('categories').select('id,name,icon_key').order('name'),
      _client
          .from('items')
          .select(
            'id,category_id,name,price,party_surcharge,stock_quantity,is_available,stock_source_item_id,stock_units_per_sale,stock_source:items!stock_source_item_id(name,stock_quantity)',
          )
          .eq('is_available', true)
          .order('name'),
      _client
          .from('item_modifiers')
          .select('id,item_id,name,price,is_available')
          .eq('is_available', true)
          .order('sort_order')
          .order('name'),
      _fetchPriceBatches(),
    ]);
    final categoryRows = (values[0] as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
    final itemRows = (values[1] as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
    final modifierRows = (values[2] as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
    final batchRows = (values[3] as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
    final modifiersByItem = <String, List<Map<String, dynamic>>>{};
    for (final row in modifierRows) {
      modifiersByItem.putIfAbsent(row['item_id'] as String, () => []).add(row);
    }
    final batchesByItem = <String, List<Map<String, dynamic>>>{};
    for (final row in batchRows) {
      batchesByItem.putIfAbsent(row['item_id'] as String, () => []).add(row);
    }
    final serializedItems = itemRows
        .map(
          (row) => {
            ...row,
            'modifiers': modifiersByItem[row['id']] ?? const [],
            'stock_price_batches': batchesByItem[row['id']] ?? const [],
          },
        )
        .toList(growable: false);
    await Future.wait([
      (await _prefs).setString(_categoriesKey, jsonEncode(categoryRows)),
      (await _prefs).setString(_itemsKey, jsonEncode(serializedItems)),
    ]);
    _categoriesFromCache = false;
    _itemsFromCache = false;
    return MenuCatalog(
      categories: categoryRows.map(Category.fromJson).toList(growable: false),
      items: _decodeItems(serializedItems),
    );
  }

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
          .select(
            'id,category_id,name,price,party_surcharge,stock_quantity,is_available,stock_source_item_id,stock_units_per_sale,stock_source:items!stock_source_item_id(name,stock_quantity)',
          )
          .eq('is_available', true)
          .order('name');
      final related = await Future.wait<dynamic>([
        _client
            .from('item_modifiers')
            .select('id,item_id,name,price,is_available')
            .eq('is_available', true)
            .order('sort_order')
            .order('name'),
        _fetchPriceBatches(),
      ]);
      final modifierRows = related[0] as List;
      final batchRows = related[1] as List;
      final modifiersByItem = <String, List<Map<String, dynamic>>>{};
      for (final row in modifierRows) {
        modifiersByItem
            .putIfAbsent(row['item_id'] as String, () => [])
            .add(Map<String, dynamic>.from(row));
      }
      final batchesByItem = <String, List<Map<String, dynamic>>>{};
      for (final raw in batchRows) {
        final row = Map<String, dynamic>.from(raw as Map);
        batchesByItem.putIfAbsent(row['item_id'] as String, () => []).add(row);
      }
      final serialized = rows
          .map(
            (row) => {
              ...Map<String, dynamic>.from(row),
              'modifiers': modifiersByItem[row['id']] ?? const [],
              'stock_price_batches': batchesByItem[row['id']] ?? const [],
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
          partySurcharge: item.partySurcharge,
          stockQuantity: item.stockQuantity,
          stockSourceItemId: item.stockSourceItemId,
          stockSourceName: item.stockSourceName,
          stockUnitsPerSale: item.stockUnitsPerSale,
          sourceStockQuantity: item.sourceStockQuantity,
          stockPriceBatches: item.stockPriceBatches,
          isAvailable: item.isAvailable,
          modifiers: List.unmodifiable(modifiers),
        );
      })
      .toList(growable: false);

  Future<List<dynamic>> _fetchPriceBatches() async {
    try {
      return await _client
          .from('item_stock_price_batches')
          .select('id,item_id,selling_price,remaining_quantity,received_at')
          .gt('remaining_quantity', 0)
          .order('received_at')
          .order('id');
    } on PostgrestException catch (error) {
      if (error.code == '42P01' || error.code == 'PGRST205') return const [];
      rethrow;
    }
  }
}
