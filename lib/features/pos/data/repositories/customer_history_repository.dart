import 'package:supabase_flutter/supabase_flutter.dart';

class CustomerHistoryRepository {
  CustomerHistoryRepository(this._client);
  final SupabaseClient _client;

  Future<bool> isEnabled() async {
    final rows = await _client
        .from('admin_profile')
        .select('customer_history_enabled')
        .limit(1);
    return rows.isNotEmpty && rows.first['customer_history_enabled'] == true;
  }

  Future<void> linkOrder(int orderNumber, String phone) => _client.rpc(
    'link_order_customer',
    params: {'p_order_number': orderNumber, 'p_phone': phone},
  );
}
