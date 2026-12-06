import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/data/app_data_sync.dart';
import '../../../../core/data/paged_fetch.dart';
import '../../../accounts/data/business_report.dart';

class UnpaidBillsSummary {
  const UnpaidBillsSummary({
    required this.count,
    required this.totalCents,
    required this.oldestDate,
    required this.oldestAgeDays,
    required this.over30DaysCount,
  });

  final int count, totalCents, oldestAgeDays, over30DaysCount;
  final DateTime? oldestDate;

  static UnpaidBillsSummary fromRows(
    Iterable<Map<String, dynamic>> rows, {
    required DateTime today,
  }) {
    var count = 0, total = 0, oldestAge = 0, over30 = 0;
    DateTime? oldest;
    final localToday = BusinessDate.date(today);
    for (final row in rows) {
      final created = DateTime.parse(row['created_at'] as String).toUtc();
      final localDay = BusinessDate.date(
        created.add(const Duration(hours: 5, minutes: 30)),
      );
      final age = localToday.difference(localDay).inDays;
      count++;
      total += ((row['total_amount'] as num) * 100).round();
      if (oldest == null || localDay.isBefore(oldest)) {
        oldest = localDay;
        oldestAge = age < 0 ? 0 : age;
      }
      if (age > 30) over30++;
    }
    return UnpaidBillsSummary(
      count: count,
      totalCents: total,
      oldestDate: oldest,
      oldestAgeDays: oldestAge,
      over30DaysCount: over30,
    );
  }
}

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

  Future<Map<String, dynamic>> saveCustomerInvoice({
    required Map<String, dynamic> bill,
    required String customerName,
    required String customerContact,
    required DateTime dueDate,
    required String invoiceNote,
  }) async {
    final response = await _client.rpc(
      'create_customer_invoice',
      params: {
        'p_bill_id': bill['id'],
        'p_order_type': bill['order_type'],
        'p_items': bill['items'],
        'p_display_items': bill['display_items'],
        'p_pending_batches': bill['pending_batches'],
        'p_discount_amount': bill['discount_amount'],
        'p_total_amount': bill['total_amount'],
        'p_customer_name': customerName,
        'p_customer_contact': customerContact,
        'p_due_date': dueDate.toIso8601String().split('T').first,
        'p_invoice_note': invoiceNote,
      },
    );
    AppDataSync.changed({AppDataArea.orders});
    return Map<String, dynamic>.from(response as Map);
  }

  Future<List<Map<String, dynamic>>> pending() async {
    return fetchAllPages((from, to) async {
      final rows = await _client
          .from('unpaid_bills')
          .select()
          .order('created_at', ascending: false)
          .order('id', ascending: false)
          .range(from, to);
      return rows.map((row) => Map<String, dynamic>.from(row)).toList();
    });
  }

  Future<UnpaidBillsSummary> pendingSummary() async {
    final rows = await fetchAllPages((from, to) async {
      final page = await _client
          .from('unpaid_bills')
          .select('id,created_at,total_amount')
          .order('created_at', ascending: false)
          .order('id', ascending: false)
          .range(from, to);
      return page.map((row) => Map<String, dynamic>.from(row)).toList();
    });
    return UnpaidBillsSummary.fromRows(rows, today: BusinessDate.today());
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
