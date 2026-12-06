import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/data/app_data_sync.dart';
import '../../../core/data/paged_fetch.dart';
import 'asset_record.dart';

class AssetRepository {
  AssetRepository(this.client);

  final SupabaseClient client;

  Future<List<AssetCategory>> fetchCategories() async {
    final rows = await fetchAllPages((from, to) async {
      final page = await client
          .from('asset_categories')
          .select('id,name,is_active')
          .order('name')
          .range(from, to);
      return page.map((row) => Map<String, dynamic>.from(row)).toList();
    });
    return rows.map(AssetCategory.fromJson).toList(growable: false);
  }

  Future<void> saveCategory(String name) async {
    await client
        .from('asset_categories')
        .insert({'name': name.trim()})
        .select('id')
        .single();
    AppDataSync.changed({AppDataArea.assets});
  }

  Future<void> setCategoryActive(String id, bool isActive) async {
    final rows = await client
        .from('asset_categories')
        .update({'is_active': isActive})
        .eq('id', id)
        .select('id');
    if (rows.length != 1) {
      throw const PostgrestException(
        message: 'Asset category was not updated. Refresh and try again.',
        code: 'POS_ASSET_CATEGORY_NOT_UPDATED',
      );
    }
    AppDataSync.changed({AppDataArea.assets});
  }

  Future<List<AssetRecord>> fetchAssets() async {
    final rows = await fetchAllPages((from, to) async {
      final page = await client
          .from('assets')
          .select(
            'id,name,category,quantity,purchase_cost,purchase_date,status,asset_code,notes',
          )
          .order('name')
          .order('id')
          .range(from, to);
      return page.map((row) => Map<String, dynamic>.from(row)).toList();
    });
    return rows.map(AssetRecord.fromJson).toList(growable: false);
  }

  Future<void> createAsset({
    required String name,
    required String category,
    required int quantity,
    required double purchaseCost,
    required AssetStatus status,
    required DateTime? purchaseDate,
    required String? assetCode,
    required String? notes,
  }) async {
    await client
        .from('assets')
        .insert(
          _values(
            name: name,
            category: category,
            quantity: quantity,
            purchaseCost: purchaseCost,
            status: status,
            purchaseDate: purchaseDate,
            assetCode: assetCode,
            notes: notes,
          ),
        )
        .select('id')
        .single();
    AppDataSync.changed({AppDataArea.assets});
  }

  Future<void> updateAsset({
    required String id,
    required String name,
    required String category,
    required int quantity,
    required double purchaseCost,
    required AssetStatus status,
    required DateTime? purchaseDate,
    required String? assetCode,
    required String? notes,
  }) async {
    final rows = await client
        .from('assets')
        .update(
          _values(
            name: name,
            category: category,
            quantity: quantity,
            purchaseCost: purchaseCost,
            status: status,
            purchaseDate: purchaseDate,
            assetCode: assetCode,
            notes: notes,
          ),
        )
        .eq('id', id)
        .select('id');
    if (rows.length != 1) {
      throw const PostgrestException(
        message: 'Asset was not updated. Refresh the list and try again.',
        code: 'POS_ASSET_NOT_UPDATED',
      );
    }
    AppDataSync.changed({AppDataArea.assets});
  }

  Future<void> setStatus(String id, AssetStatus status) async {
    final rows = await client
        .from('assets')
        .update({'status': status.databaseValue})
        .eq('id', id)
        .select('id');
    if (rows.length != 1) {
      throw const PostgrestException(
        message: 'Asset status was not changed. Refresh the list and retry.',
        code: 'POS_ASSET_STATUS_NOT_UPDATED',
      );
    }
    AppDataSync.changed({AppDataArea.assets});
  }

  Future<void> deleteAsset(String id) async {
    final rows = await client.from('assets').delete().eq('id', id).select('id');
    if (rows.length != 1) {
      throw const PostgrestException(
        message: 'Asset was not deleted. Refresh the list and retry.',
        code: 'POS_ASSET_NOT_DELETED',
      );
    }
    AppDataSync.changed({AppDataArea.assets});
  }

  Map<String, dynamic> _values({
    required String name,
    required String category,
    required int quantity,
    required double purchaseCost,
    required AssetStatus status,
    required DateTime? purchaseDate,
    required String? assetCode,
    required String? notes,
  }) => {
    'name': name.trim(),
    'category': category,
    'quantity': quantity,
    'purchase_cost': purchaseCost,
    'purchase_date': purchaseDate?.toIso8601String().split('T').first,
    'status': status.databaseValue,
    'asset_code': _nullIfEmpty(assetCode),
    'notes': _nullIfEmpty(notes),
  };

  String? _nullIfEmpty(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}
