import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/data/app_data_sync.dart';

class UnpaidBillRepository {
  UnpaidBillRepository(this._client);
  final SupabaseClient _client;

  Future<void> save(Map<String, dynamic> bill) async {
    await _client.from('unpaid_bills').insert(bill);
    AppDataSync.changed({AppDataArea.orders});
  }

  Future<List<Map<String, dynamic>>> pending() async {
    final rows = await _client
        .from('unpaid_bills')
        .select()
        .order('created_at', ascending: false);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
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
