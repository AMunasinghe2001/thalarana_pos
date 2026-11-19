import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/data/app_data_sync.dart';
import 'business_report.dart';

class AccountsRepository {
  AccountsRepository(this.client);
  final SupabaseClient client;
  Future<BusinessReport> fetch(ReportRange range) async {
    final data = await client.rpc(
      'get_business_report',
      params: {
        'p_start': BusinessDate.iso(range.start),
        'p_end': BusinessDate.iso(range.end),
        'p_bucket': range.bucket,
      },
    );
    return BusinessReport.fromJson(data as Map<String, dynamic>);
  }

  Future<List<ProductSales>> fetchTopProducts(ReportRange range) async {
    final rows = await client.rpc(
      'get_top_selling_products',
      params: {
        'p_start': BusinessDate.iso(range.start),
        'p_end': BusinessDate.iso(range.end),
        'p_limit': 8,
      },
    );
    return (rows as List)
        .map((row) => ProductSales.fromJson(row as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<void> add({
    required String requestId,
    required DateTime date,
    required String type,
    required int cents,
    required String category,
    required String note,
  }) async {
    await client.rpc(
      'add_finance_entry',
      params: {
        'p_request_id': requestId,
        'p_date': BusinessDate.iso(date),
        'p_type': type,
        'p_amount_cents': cents,
        'p_category': category.trim(),
        'p_note': note.trim(),
      },
    );
    AppDataSync.changed({AppDataArea.accounts});
  }

  Future<void> voidEntry(String id) async {
    await client.rpc('void_finance_entry', params: {'p_id': id});
    AppDataSync.changed({AppDataArea.accounts});
  }
}

String accountsError(Object error) {
  if (error is PostgrestException) {
    if (error.code == 'PGRST202' ||
        error.code == '42P01' ||
        error.code == '42703') {
      return 'Accounts database setup is missing. Run business_accounts.sql and configure report permissions in Supabase.';
    }
    if (error.code == '42501') {
      return 'Your account cannot access these records. Check Supabase report/ledger permissions.';
    }
    return error.message;
  }
  return 'Could not confirm the request. Check your connection and refresh before retrying.';
}
