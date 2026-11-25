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

  Future<void> markIssued(String id) async {
    await _client
        .from('unpaid_bills')
        .update({'issued_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', id);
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
