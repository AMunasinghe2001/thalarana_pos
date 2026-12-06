import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/data/app_data_sync.dart';
import '../../../core/data/paged_fetch.dart';
import 'asset_record.dart';

class AssetRepository {
  AssetRepository(this.client);

  final SupabaseClient client;

  Future<List<AssetCategory>> fetchCategories() async {
    List<Map<String, dynamic>> rows;
    try {
      rows = await _fetchCategories(selectIcons: true);
    } on PostgrestException catch (error) {
      if (error.code != '42703') rethrow;
      // Keep the Assets screens usable on databases that have not yet applied
      // asset_category_icons.sql. Category icons then use built-in defaults.
      rows = await _fetchCategories(selectIcons: false);
    }
    return rows.map(AssetCategory.fromJson).toList(growable: false);
  }

  Future<bool> saveCategory(String name, String iconKey) async {
    var iconSaved = true;
    try {
      await client
          .from('asset_categories')
          .insert({'name': name.trim(), 'icon_key': iconKey})
          .select('id')
          .single();
    } on PostgrestException catch (error) {
      if (error.code != '42703') rethrow;
      await client
          .from('asset_categories')
          .insert({'name': name.trim()})
          .select('id')
          .single();
      iconSaved = false;
    }
    AppDataSync.changed({AppDataArea.assets});
    return iconSaved;
  }

  Future<bool> updateCategory({
    required String id,
    required String name,
    required String iconKey,
  }) async {
    var iconSaved = true;
    List<Map<String, dynamic>> rows;
    try {
      rows = await client
          .from('asset_categories')
          .update({'name': name.trim(), 'icon_key': iconKey})
          .eq('id', id)
          .select('id');
    } on PostgrestException catch (error) {
      if (error.code != '42703') rethrow;
      rows = await client
          .from('asset_categories')
          .update({'name': name.trim()})
          .eq('id', id)
          .select('id');
      iconSaved = false;
    }
    if (rows.length != 1) {
      throw const PostgrestException(
        message: 'Asset category was not updated. Refresh and try again.',
        code: 'POS_ASSET_CATEGORY_NOT_UPDATED',
      );
    }
    AppDataSync.changed({AppDataArea.assets});
    return iconSaved;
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
            'id,name,category,quantity,purchase_cost,paid_amount,purchase_date,status,asset_code,notes',
          )
          .order('name')
          .order('id')
          .range(from, to);
      return page.map((row) => Map<String, dynamic>.from(row)).toList();
    });
    return rows.map(AssetRecord.fromJson).toList(growable: false);
  }

  Future<void> createAsset({
    required String requestId,
    required String name,
    required String category,
    required int quantity,
    required double purchaseCost,
    required int paidNowCents,
    required DateTime paymentDate,
    required String paymentMethod,
    required AssetStatus status,
    required DateTime? purchaseDate,
    required String? assetCode,
    required String? notes,
  }) async {
    await client.rpc(
      'create_asset_with_payment',
      params: {
        'p_request_id': requestId,
        'p_name': name.trim(),
        'p_category': category,
        'p_quantity': quantity,
        'p_purchase_cost': purchaseCost,
        'p_paid_now_cents': paidNowCents,
        'p_payment_date': paymentDate.toIso8601String().split('T').first,
        'p_payment_method': paymentMethod,
        'p_purchase_date': purchaseDate?.toIso8601String().split('T').first,
        'p_status': status.databaseValue,
        'p_asset_code': _nullIfEmpty(assetCode),
        'p_notes': _nullIfEmpty(notes),
      },
    );
    _changed();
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
        message:
            'Asset status could not be updated. Verify Admin access and retry.',
        // RLS returns zero rows for an expired Admin PIN session instead of
        // raising 42501. Use the permission code so the shared Admin PIN
        // retry flow can re-verify the session before retrying the update.
        code: '42501',
      );
    }
    AppDataSync.changed({AppDataArea.assets});
  }

  Future<void> recordPayment({
    required String assetId,
    required int amountCents,
    required DateTime paymentDate,
    required String paymentMethod,
    required String requestId,
    String? note,
  }) async {
    await client.rpc(
      'record_asset_payment',
      params: {
        'p_asset_id': assetId,
        'p_amount_cents': amountCents,
        'p_payment_date': paymentDate.toIso8601String().split('T').first,
        'p_payment_method': paymentMethod,
        'p_request_id': requestId,
        'p_note': _nullIfEmpty(note),
      },
    );
    _changed();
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

  void _changed() =>
      AppDataSync.changed({AppDataArea.assets, AppDataArea.accounts});

  Future<List<Map<String, dynamic>>> _fetchCategories({
    required bool selectIcons,
  }) async => fetchAllPages((from, to) async {
    final page = await client
        .from('asset_categories')
        .select(
          selectIcons ? 'id,name,is_active,icon_key' : 'id,name,is_active',
        )
        .order('name')
        .range(from, to);
    return page.map((row) => Map<String, dynamic>.from(row)).toList();
  });
}
