import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/data/paged_fetch.dart';
import '../../../core/data/app_data_sync.dart';
import '../../accounts/data/business_report.dart';
import '../../pos/data/models/menu_models.dart';

class InventoryRepository {
  InventoryRepository(this.client);
  final SupabaseClient client;

  Future<List<ItemModifier>> fetchModifiers(String itemId) async {
    final rows = await client
        .from('item_modifiers')
        .select('id,item_id,name,price,is_available')
        .eq('item_id', itemId)
        .order('sort_order')
        .order('name');
    return rows.map(ItemModifier.fromJson).toList();
  }

  Future<void> addModifier(String itemId, String name, double price) async {
    await client.from('item_modifiers').insert({
      'item_id': itemId,
      'name': name.trim(),
      'price': price,
      'is_available': true,
    });
    AppDataSync.changed({AppDataArea.menu});
  }

  Future<void> setModifierAvailable(String id, bool available) async {
    await client
        .from('item_modifiers')
        .update({'is_available': available})
        .eq('id', id);
    AppDataSync.changed({AppDataArea.menu});
  }

  Future<List<MenuItem>> fetchItems() async {
    final rows = await client
        .from('items')
        .select(
          'id,category_id,name,price,default_cost,party_surcharge,stock_quantity,is_available,stock_source_item_id,stock_units_per_sale,stock_source:items!stock_source_item_id(name,stock_quantity)',
        )
        .order('name');
    return rows.map(MenuItem.fromJson).toList();
  }

  Future<void> createCategory(String name, {required String iconKey}) async {
    await client
        .from('categories')
        .insert({'name': name.trim(), 'icon_key': iconKey})
        .select('id')
        .single();
    AppDataSync.changed({AppDataArea.menu});
  }

  Future<void> updateCategoryIcon(String categoryId, String iconKey) async {
    final rows = await client
        .from('categories')
        .update({'icon_key': iconKey})
        .eq('id', categoryId)
        .select('id');
    if (rows.length != 1) {
      throw const PostgrestException(
        message:
            'Category icon was not saved. The category may no longer exist or UPDATE access is denied. Refresh inventory and check Supabase category permissions.',
        code: 'POS_CATEGORY_NOT_UPDATED',
      );
    }
    AppDataSync.changed({AppDataArea.menu});
  }

  Future<void> updateCategory({
    required String categoryId,
    required String name,
    required String iconKey,
  }) async {
    final rows = await client
        .from('categories')
        .update({'name': name.trim(), 'icon_key': iconKey})
        .eq('id', categoryId)
        .select('id');
    if (rows.length != 1) {
      throw const PostgrestException(
        message:
            'Category was not saved. The category may no longer exist or UPDATE access is denied.',
        code: 'POS_CATEGORY_NOT_UPDATED',
      );
    }
    AppDataSync.changed({AppDataArea.menu});
  }

  Future<void> createItem({
    required String name,
    required String categoryId,
    required double price,
    double? defaultCost,
    double partySurcharge = 0,
    int? stock,
    String? stockSourceItemId,
    int stockUnitsPerSale = 1,
  }) async {
    await client
        .from('items')
        .insert({
          'name': name.trim(),
          'category_id': categoryId,
          'price': price,
          'default_cost': defaultCost,
          'party_surcharge': partySurcharge,
          'stock_quantity': stock,
          'stock_source_item_id': stockSourceItemId,
          'stock_units_per_sale': stockUnitsPerSale,
          'is_available': true,
        })
        .select('id')
        .single();
    AppDataSync.changed({AppDataArea.menu});
  }

  Future<void> updateItem({
    required String itemId,
    required String name,
    required String categoryId,
    required double price,
    double? defaultCost,
    required double partySurcharge,
    required int? stock,
    required String? stockSourceItemId,
    required int stockUnitsPerSale,
  }) async {
    final rows = await client
        .from('items')
        .update({
          'name': name.trim(),
          'category_id': categoryId,
          'price': price,
          'default_cost': defaultCost,
          'party_surcharge': partySurcharge,
          'stock_quantity': stock,
          'stock_source_item_id': stockSourceItemId,
          'stock_units_per_sale': stockUnitsPerSale,
        })
        .eq('id', itemId)
        .select('id');
    if (rows.length != 1) {
      throw const PostgrestException(
        message:
            'Item was not updated. It may no longer exist or UPDATE access is denied.',
        code: 'POS_ITEM_NOT_UPDATED',
      );
    }
    AppDataSync.changed({AppDataArea.menu});
  }

  Future<void> setPartySurcharge(String itemId, double amount) async {
    try {
      await client.rpc(
        'set_item_party_surcharge',
        params: {'p_item_id': itemId, 'p_amount': amount},
      );
    } on PostgrestException catch (error) {
      if (error.code != 'PGRST202') rethrow;
      try {
        final rows = await client
            .from('items')
            .update({'party_surcharge': amount})
            .eq('id', itemId)
            .select('id');
        if (rows.length != 1) throw StateError('Item update was not permitted');
      } catch (_) {
        throw StateError(
          'Party pricing is not installed in Supabase. Run '
          'supabase/party_item_surcharges.sql in the SQL Editor.',
        );
      }
    }
    AppDataSync.changed({AppDataArea.menu});
  }

  Future<int> addStock(
    String itemId,
    int quantity, {
    double? newSellingPrice,
  }) async {
    final result = newSellingPrice == null
        ? await client.rpc(
            'add_item_stock',
            params: {'p_item_id': itemId, 'p_quantity': quantity},
          )
        : await client.rpc(
            'add_item_stock_with_price',
            params: {
              'p_item_id': itemId,
              'p_quantity': quantity,
              'p_new_price': newSellingPrice,
            },
          );
    AppDataSync.changed({AppDataArea.menu});
    return (result as num).toInt();
  }

  Future<int> adjustStock({
    required String itemId,
    required int quantity,
    required String reason,
    required String note,
  }) async {
    final result = await client.rpc(
      'adjust_item_stock',
      params: {
        'p_item_id': itemId,
        'p_quantity': quantity,
        'p_reason': reason,
        'p_note': note.trim(),
      },
    );
    AppDataSync.changed({AppDataArea.menu});
    return (result as num).toInt();
  }

  Future<List<Map<String, dynamic>>> stockAdjustments(String itemId) async {
    final rows = await client.rpc(
      'get_stock_adjustment_history',
      params: {'p_item_id': itemId, 'p_limit': 8},
    );
    return (rows as List).cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> stockAdjustmentLog({
    String search = '',
    int offset = 0,
    int limit = 50,
  }) async {
    final rows = await client.rpc(
      'list_stock_adjustments',
      params: {'p_search': search.trim(), 'p_limit': limit, 'p_offset': offset},
    );
    return (rows as List).cast<Map<String, dynamic>>();
  }

  Future<List<StockValuationLine>> fetchStockValuation() async {
    final rows = await client.rpc('get_stock_valuation_report');
    return (rows as List)
        .map(
          (row) => StockValuationLine.fromJson(Map<String, dynamic>.from(row)),
        )
        .toList(growable: false);
  }

  Future<List<WastageLine>> fetchWastage(
    ReportRange range, {
    bool includeCost = true,
  }) async {
    final start = '${BusinessDate.iso(range.start)} 00:00:00+05:30';
    final end =
        '${BusinessDate.iso(range.end.add(const Duration(days: 1)))} 00:00:00+05:30';
    final rows = await fetchAllPages((from, to) async {
      final page = await client
          .from('stock_adjustments')
          .select('id,item_id,item_name,quantity,reason,note,created_at')
          .inFilter('reason', ['damaged', 'expired', 'lost', 'other'])
          .gte('created_at', start)
          .lt('created_at', end)
          .order('created_at', ascending: false)
          .order('id', ascending: false)
          .range(from, to);
      return page.map((row) => Map<String, dynamic>.from(row)).toList();
    });
    Map<String, double?> costByItem = const {};
    if (includeCost) {
      try {
        costByItem = {
          for (final line in await fetchStockValuation())
            if (line.itemId != null) line.itemId!: line.effectiveUnitCost,
        };
      } catch (_) {
        // Missing valuation data must not hide known adjustment quantities.
      }
    }
    return rows
        .map((row) => WastageLine.fromJson(row, costByItem[row['item_id']]))
        .toList(growable: false);
  }

  Future<List<NonTrackedMarginLine>> fetchNonTrackedMargins() async {
    final rows = await client.rpc('get_non_tracked_margin_report');
    return (rows as List)
        .map(
          (row) =>
              NonTrackedMarginLine.fromJson(Map<String, dynamic>.from(row)),
        )
        .toList(growable: false);
  }
}

class WastageLine {
  const WastageLine({
    required this.itemName,
    required this.quantity,
    required this.reason,
    required this.note,
    required this.createdAt,
    required this.currentUnitCost,
  });

  final String itemName, reason, note;
  final int quantity;
  final DateTime createdAt;
  final double? currentUnitCost;

  int? get estimatedCostCents => currentUnitCost == null
      ? null
      : (currentUnitCost! * quantity * 100).round();

  factory WastageLine.fromJson(Map<String, dynamic> row, double? unitCost) =>
      WastageLine(
        itemName: row['item_name'] as String? ?? 'Unknown item',
        quantity: (row['quantity'] as num).toInt(),
        reason: row['reason'] as String,
        note: row['note'] as String? ?? '',
        createdAt: DateTime.parse(row['created_at'] as String).toUtc(),
        currentUnitCost: unitCost,
      );
}

class WastageSummary {
  const WastageSummary({
    required this.totalUnits,
    required this.knownCostCents,
    required this.unknownCostUnits,
    required this.unitsByReason,
    required this.knownCostByReason,
    required this.unknownUnitsByReason,
  });

  final int totalUnits, knownCostCents, unknownCostUnits;
  final Map<String, int> unitsByReason;
  final Map<String, int> knownCostByReason, unknownUnitsByReason;

  factory WastageSummary.fromLines(Iterable<WastageLine> lines) {
    var units = 0, knownCost = 0, unknownUnits = 0;
    final reasons = <String, int>{
      'damaged': 0,
      'expired': 0,
      'lost': 0,
      'other': 0,
    };
    final costs = <String, int>{for (final reason in reasons.keys) reason: 0};
    final unknown = <String, int>{for (final reason in reasons.keys) reason: 0};
    for (final line in lines) {
      units += line.quantity;
      reasons.update(
        line.reason,
        (value) => value + line.quantity,
        ifAbsent: () => line.quantity,
      );
      final cost = line.estimatedCostCents;
      if (cost == null) {
        unknownUnits += line.quantity;
        unknown.update(
          line.reason,
          (value) => value + line.quantity,
          ifAbsent: () => line.quantity,
        );
      } else {
        knownCost += cost;
        costs.update(
          line.reason,
          (value) => value + cost,
          ifAbsent: () => cost,
        );
      }
    }
    return WastageSummary(
      totalUnits: units,
      knownCostCents: knownCost,
      unknownCostUnits: unknownUnits,
      unitsByReason: reasons,
      knownCostByReason: costs,
      unknownUnitsByReason: unknown,
    );
  }
}

class StockValuationLine {
  const StockValuationLine({
    this.itemId,
    required this.itemName,
    required this.categoryName,
    required this.stockQuantity,
    required this.costKnownQuantity,
    this.costEstimatedQuantity = 0,
    this.costHistoryQuantity = 0,
    this.costDefaultQuantity = 0,
    this.costSourceBreakdownAvailable = false,
    required this.costUnknownQuantity,
    required this.costValue,
    this.knownCostValue = 0,
    this.estimatedCostValue = 0,
    required this.retailValue,
    this.effectiveUnitCost,
    this.unitProfit,
    this.expectedProfitOnStock,
  });

  final String? itemId;
  final String itemName, categoryName;
  final int stockQuantity, costKnownQuantity, costEstimatedQuantity;
  final int costHistoryQuantity, costDefaultQuantity, costUnknownQuantity;
  final bool costSourceBreakdownAvailable;
  final double costValue, knownCostValue, estimatedCostValue, retailValue;
  final double? effectiveUnitCost, unitProfit, expectedProfitOnStock;

  factory StockValuationLine.fromJson(Map<String, dynamic> json) {
    final quantity = (json['stock_quantity'] as num).toInt();
    final unknown = (json['cost_unknown_quantity'] as num).toInt();
    final cost = (json['cost_value'] as num).toDouble();
    final retail = (json['retail_value'] as num).toDouble();
    final hasBreakdown = json.containsKey('cost_estimated_quantity');
    final legacyResolved = (json['cost_known_quantity'] as num).toInt();
    final unitCost =
        (json['effective_unit_cost'] as num?)?.toDouble() ??
        (quantity > 0 && unknown == 0 ? cost / quantity : null);
    return StockValuationLine(
      itemId: json['item_id'] as String?,
      itemName: json['item_name'] as String,
      categoryName: json['category_name'] as String? ?? 'Uncategorised',
      stockQuantity: quantity,
      costKnownQuantity: hasBreakdown ? legacyResolved : 0,
      costEstimatedQuantity: hasBreakdown
          ? (json['cost_estimated_quantity'] as num).toInt()
          : legacyResolved,
      costHistoryQuantity:
          (json['cost_history_quantity'] as num?)?.toInt() ?? 0,
      costDefaultQuantity:
          (json['cost_default_quantity'] as num?)?.toInt() ?? 0,
      costSourceBreakdownAvailable: hasBreakdown,
      costUnknownQuantity: unknown,
      costValue: cost,
      knownCostValue: hasBreakdown
          ? (json['known_cost_value'] as num).toDouble()
          : 0,
      estimatedCostValue: hasBreakdown
          ? (json['estimated_cost_value'] as num).toDouble()
          : cost,
      retailValue: retail,
      effectiveUnitCost: unitCost,
      unitProfit:
          (json['unit_profit'] as num?)?.toDouble() ??
          (unitCost == null ? null : retail / quantity - unitCost),
      expectedProfitOnStock:
          (json['expected_profit_on_stock'] as num?)?.toDouble() ??
          (unknown == 0 ? retail - cost : null),
    );
  }
}

class NonTrackedMarginLine {
  const NonTrackedMarginLine({
    required this.itemName,
    required this.sellingPrice,
    required this.estimatedUnitCost,
    required this.unitMargin,
    required this.costState,
  });

  final String itemName, costState;
  final double sellingPrice;
  final double? estimatedUnitCost, unitMargin;

  factory NonTrackedMarginLine.fromJson(Map<String, dynamic> json) =>
      NonTrackedMarginLine(
        itemName: json['item_name'] as String,
        sellingPrice: (json['selling_price'] as num).toDouble(),
        estimatedUnitCost: (json['estimated_unit_cost'] as num?)?.toDouble(),
        unitMargin: (json['unit_margin'] as num?)?.toDouble(),
        costState: json['cost_state'] as String,
      );
}
