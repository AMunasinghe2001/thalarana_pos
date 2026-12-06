import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/data/app_data_sync.dart';
import '../../../core/data/paged_fetch.dart';
import 'business_report.dart';

class FinanceCategory {
  const FinanceCategory({
    required this.id,
    required this.type,
    required this.name,
    this.isActive = true,
  });
  final String id;
  final String type;
  final String name;
  final bool isActive;

  factory FinanceCategory.fromJson(Map<String, dynamic> json) =>
      FinanceCategory(
        id: json['id'] as String,
        type: json['entry_type'] as String,
        name: json['name'] as String,
        isActive: json['is_active'] as bool? ?? true,
      );
}

class AccountsRepository {
  AccountsRepository(this.client);
  final SupabaseClient client;

  Future<List<FinanceCategory>> fetchCategories(String type) async {
    final rows = await client.rpc(
      'list_finance_categories',
      params: {'p_type': type},
    );
    return (rows as List)
        .map((row) => FinanceCategory.fromJson(row as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<List<FinanceCategory>> fetchAllCategories() async {
    final rows = await client.rpc(
      'list_finance_categories',
      params: {'p_type': null},
    );
    return (rows as List)
        .map((row) => FinanceCategory.fromJson(row as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<void> saveCategory({
    required String type,
    required String name,
  }) async {
    await client.rpc(
      'save_finance_category',
      params: {'p_type': type, 'p_name': name.trim()},
    );
    AppDataSync.changed({AppDataArea.accounts});
  }

  Future<void> renameCategory({
    required String id,
    required String name,
  }) async {
    await client.rpc(
      'rename_finance_category',
      params: {'p_id': id, 'p_name': name.trim()},
    );
    AppDataSync.changed({AppDataArea.accounts});
  }

  Future<void> setCategoryActive(String id, bool active) async {
    await client.rpc(
      'set_finance_category_active',
      params: {'p_id': id, 'p_active': active},
    );
    AppDataSync.changed({AppDataArea.accounts});
  }

  Future<BusinessReport> fetch(ReportRange range) async {
    dynamic data;
    try {
      data = await _fetchReport(range, range.bucket);
    } on PostgrestException catch (error) {
      // Older installations only accepted day/month. Keep Today's dashboard
      // usable until the hourly report migration has been applied.
      if (range.bucket != 'hour' ||
          !error.message.contains('Choose a valid report period')) {
        rethrow;
      }
      data = await _fetchReport(range, 'day');
    }
    return BusinessReport.fromJson(data as Map<String, dynamic>);
  }

  /// Full finance ledger for report preview/export. The overview RPC embeds
  /// only 100 recent entries so it stays small on the dashboard.
  Future<List<FinanceEntry>> fetchFinanceEntries(ReportRange range) async {
    final rows = await fetchAllPages((from, to) async {
      final page = await client
          .from('finance_entries')
          .select(
            'id,entry_date,entry_type,amount,category,note,created_at,voided_at',
          )
          .gte('entry_date', BusinessDate.iso(range.start))
          .lte('entry_date', BusinessDate.iso(range.end))
          .isFilter('voided_at', null)
          .order('entry_date', ascending: false)
          .order('created_at', ascending: false)
          .order('id', ascending: false)
          .range(from, to);
      return page.map((row) => Map<String, dynamic>.from(row)).toList();
    });
    return rows
        .map(
          (row) => FinanceEntry.fromJson({
            ...row,
            'amount_cents': ((row['amount'] as num) * 100).round(),
            'category': row['category'] ?? '',
            'note': row['note'] ?? '',
          }),
        )
        .toList(growable: false);
  }

  Future<dynamic> _fetchReport(ReportRange range, String bucket) => client.rpc(
    'get_business_report',
    params: {
      'p_start': BusinessDate.iso(range.start),
      'p_end': BusinessDate.iso(range.end),
      'p_bucket': bucket,
    },
  );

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

  Future<RealizedProfitSummary> fetchRealizedProfit(ReportRange range) async {
    final rows = await client.rpc(
      'get_realized_profit_report',
      params: {
        'p_start': BusinessDate.iso(range.start),
        'p_end': BusinessDate.iso(range.end),
      },
    );
    return RealizedProfitSummary.fromJson(
      Map<String, dynamic>.from((rows as List).single as Map),
    );
  }

  Future<List<ProductSales>> fetchItemSalesMovement(ReportRange range) async =>
      _fetchSalesMovement(range, 'item');

  Future<List<ProductSales>> fetchCategorySalesMovement(
    ReportRange range,
  ) async => _fetchSalesMovement(range, 'category');

  Future<List<ProductProfitabilityRow>> fetchProductProfitability(
    ReportRange range, {
    required String group,
  }) async {
    final rows = await client.rpc(
      'get_product_profitability_report',
      params: {
        'p_start': BusinessDate.iso(range.start),
        'p_end': BusinessDate.iso(range.end),
        'p_group': group,
      },
    );
    return (rows as List)
        .map(
          (row) => ProductProfitabilityRow.fromJson(
            Map<String, dynamic>.from(row as Map),
          ),
        )
        .toList(growable: false);
  }

  Future<List<ProductSales>> _fetchSalesMovement(
    ReportRange range,
    String group,
  ) async {
    final rows = await client.rpc(
      'get_sales_movement',
      params: {
        'p_start': BusinessDate.iso(range.start),
        'p_end': BusinessDate.iso(range.end),
        'p_group': group,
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
    await addWithPaymentMethod(
      requestId: requestId,
      date: date,
      type: type,
      cents: cents,
      category: category,
      note: note,
      paymentMethod: 'other',
    );
  }

  Future<void> addWithPaymentMethod({
    required String requestId,
    required DateTime date,
    required String type,
    required int cents,
    required String category,
    required String note,
    required String paymentMethod,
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
        'p_payment_method': paymentMethod,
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
      return 'Accounts setup is missing. Run business_accounts.sql, finance_categories.sql and the development access script in Supabase.';
    }
    if (error.code == '42501') {
      return 'Your account cannot access these records. Check Supabase report/ledger permissions.';
    }
    return error.message;
  }
  return 'Could not confirm the request. Check your connection and refresh before retrying.';
}
