import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/data/app_data_sync.dart';
import '../../../core/data/paged_fetch.dart';

class CustomerInvoiceRepository {
  const CustomerInvoiceRepository(this.client);

  final SupabaseClient client;

  Future<List<Map<String, dynamic>>> unpaidInvoices() async =>
      fetchAllPages((from, to) async {
        final rows = await client
            .from('customer_invoices')
            .select()
            .eq('status', 'unpaid')
            .order('due_date')
            .order('issued_at', ascending: false)
            .range(from, to);
        return rows.map((row) => Map<String, dynamic>.from(row)).toList();
      });

  Future<int> unpaidCount() async {
    final result = await client
        .from('customer_invoices')
        .select('id')
        .eq('status', 'unpaid');
    return result.length;
  }

  Future<int> settle({
    required String invoiceNumber,
    required String paymentMethod,
    int? cashReceivedCents,
  }) async {
    final result = await client.rpc(
      'settle_customer_invoice',
      params: {
        'p_invoice_number': invoiceNumber,
        'p_payment_method': paymentMethod,
        'p_cash_received_cents': cashReceivedCents,
      },
    );
    AppDataSync.changed({AppDataArea.orders, AppDataArea.menu});
    return (result as num).toInt();
  }
}
