import '../../accounts/data/business_report.dart';

/// GRN expiry dates belong to purchase lines; only linked FIFO batches with
/// stock still on hand can create an active expiry alert.
int activeExpiringBatchCount(
  List<Map<String, dynamic>> grnLines,
  List<Map<String, dynamic>> stockBatches,
) {
  final stockedPurchases = stockBatches
      .where((batch) => (batch['remaining_quantity'] as num? ?? 0) > 0)
      .map((batch) => batch['supplier_purchase_item_id']?.toString())
      .whereType<String>()
      .toSet();
  return grnLines
      .where(
        (line) =>
            stockedPurchases.contains(line['purchase_item_id']?.toString()),
      )
      .length;
}

/// A failed query is unknown, not a valid zero-valued alert.
Future<T?> loadActionMetric<T>(
  String label,
  Future<T> Function() action,
  List<String> errors,
) async {
  try {
    return await action();
  } catch (_) {
    errors.add(label);
    return null;
  }
}

String cashDrawerAlertText(int? expectedCashCents) => expectedCashCents == null
    ? 'No shift is open'
    : 'Expected ${money(expectedCashCents)}';
