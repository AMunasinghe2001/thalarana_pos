import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/data/app_data_sync.dart';

class UnpaidBillRepository {
  UnpaidBillRepository(this._client);
  final SupabaseClient _client;

  Future<int> save(Map<String, dynamic> bill) async {
    final saved = await _client
        .from('unpaid_bills')
        .insert(bill)
        .select('order_number')
        .single();
    AppDataSync.changed({AppDataArea.orders});
    return (saved['order_number'] as num).toInt();
  }

  Future<List<Map<String, dynamic>>> pending() async {
    final rows = await _client
        .from('unpaid_bills')
        .select()
        .order('created_at', ascending: false);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> markIssued(
    String id,
    int revision,
    List<dynamic> batches,
    int batchIndex,
  ) async {
    if (batchIndex < 0 || batchIndex >= batches.length) {
      throw StateError('This pending update is no longer available.');
    }
    final updatedBatches = [
      for (final raw in batches) Map<String, dynamic>.from(raw as Map),
    ];
    if (updatedBatches[batchIndex]['issued_at'] != null) {
      throw StateError('This pending update was already issued.');
    }
    final issuedAt = DateTime.now().toUtc().toIso8601String();
    updatedBatches[batchIndex]['issued_at'] = issuedAt;
    final allIssued = updatedBatches.every(
      (batch) => batch['issued_at'] != null,
    );
    final updated = await _client
        .from('unpaid_bills')
        .update({
          'issued_at': allIssued ? issuedAt : null,
          'pending_batches': updatedBatches,
          'revision': revision + 1,
        })
        .eq('id', id)
        .eq('revision', revision)
        .isFilter('issued_at', null)
        .select('id')
        .maybeSingle();
    if (updated == null) {
      throw StateError(
        'This order changed. Refresh Pending and issue the latest version.',
      );
    }
    AppDataSync.changed({AppDataArea.orders});
  }

  Future<void> update(
    String id,
    int revision,
    Map<String, dynamic> changes,
  ) async {
    final updated = await _client
        .from('unpaid_bills')
        .update({
          ...changes,
          'revision': revision + 1,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', id)
        .eq('revision', revision)
        .select('id')
        .maybeSingle();
    if (updated == null) {
      throw StateError(
        'This unpaid order changed elsewhere. Reopen it before editing.',
      );
    }
    AppDataSync.changed({AppDataArea.orders});
  }

  Future<int> settle(String id, String payment, int? cashReceivedCents) async {
    final result = await _client.rpc(
      'settle_unpaid_bill',
      params: {
        'p_bill_id': id,
        'p_payment_method': payment,
        'p_cash_received_cents': cashReceivedCents,
      },
    );
    AppDataSync.changed({AppDataArea.orders, AppDataArea.menu});
    return (result as num).toInt();
  }
}
