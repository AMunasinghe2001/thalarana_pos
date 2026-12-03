import 'pending_fulfillment_store.dart';

/// One pending handover is one local fulfillment entry or one unissued
/// unpaid-bill batch, matching the rows in the POS Pending Orders dialog.
({int total, int takeaway}) pendingHandoverCounts(
  List<PendingFulfillment> local,
  List<Map<String, dynamic>> unpaidBills,
) {
  var total = local.length;
  var takeaway = local.where((order) => order.orderType == 'takeaway').length;
  for (final bill in unpaidBills) {
    if (bill['issued_at'] != null) continue;
    for (final raw in bill['pending_batches'] as List? ?? const []) {
      if (raw is! Map || raw['issued_at'] != null) continue;
      total++;
      if (bill['order_type'] == 'takeaway') takeaway++;
    }
  }
  return (total: total, takeaway: takeaway);
}
