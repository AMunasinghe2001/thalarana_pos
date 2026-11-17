import 'package:supabase_flutter/supabase_flutter.dart';
import 'business_report.dart';

class SummaryMetric {
  const SummaryMetric(this.label, this.orderCount, this.cents);
  factory SummaryMetric.fromJson(Map<String, dynamic> row) => SummaryMetric(
    row['label'] as String,
    (row['order_count'] as num).toInt(),
    (row['amount_cents'] as num).toInt(),
  );
  final String label;
  final int orderCount, cents;
}

class DailySalesSummary {
  DailySalesSummary.fromJson(Map<String, dynamic> data)
    : date = DateTime.parse(data['business_date'] as String),
      totalCents = (data['grand_total_cents'] as num).toInt(),
      orderCount = (data['order_count'] as num).toInt(),
      payments = List.unmodifiable(
        (data['payments'] as List).map(
          (r) => SummaryMetric.fromJson(r as Map<String, dynamic>),
        ),
      ),
      orderTypes = List.unmodifiable(
        (data['order_types'] as List).map(
          (r) => SummaryMetric.fromJson(r as Map<String, dynamic>),
        ),
      );
  final DateTime date;
  final int totalCents, orderCount;
  final List<SummaryMetric> payments, orderTypes;
  SummaryMetric payment(String key) => payments.firstWhere(
    (m) => m.label == key,
    orElse: () => SummaryMetric(key, 0, 0),
  );
}

class DailySummaryRepository {
  DailySummaryRepository(this.client);
  final SupabaseClient client;
  Future<DailySalesSummary> fetch(DateTime date) async {
    final response = await client.rpc(
      'get_daily_sales_summary',
      params: {'p_date': BusinessDate.iso(date)},
    );
    return DailySalesSummary.fromJson(response as Map<String, dynamic>);
  }
}
