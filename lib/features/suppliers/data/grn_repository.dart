import 'package:supabase_flutter/supabase_flutter.dart';

class GrnRepository {
  GrnRepository(this.client);
  final SupabaseClient client;

  Future<List<Map<String, dynamic>>> history() async {
    final rows = await client
        .from('goods_received_notes')
        .select(
          'id,grn_number,received_at,po_number,receiver_name,quality_note,purchase:supplier_purchases(purchase_number,supplier_invoice,supplier:suppliers(name))',
        )
        .order('received_at', ascending: false)
        .limit(100);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<List<Map<String, dynamic>>> lines(String grnId) async {
    final rows = await client
        .from('goods_received_note_lines')
        .select(
          'received_quantity,accepted_quantity,damaged_quantity,short_quantity,batch_number,expiry_date,quality_status,quality_note,purchase_item:supplier_purchase_items(description,quantity,units_per_purchase_unit,free_stock_units,unit_cost,subtotal,selling_price,stock_units)',
        )
        .eq('grn_id', grnId);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  /// Adds receipt-specific details after the purchase transaction has created
  /// its immutable GRN and stock movements.
  Future<void> completeReceipt({
    required String purchaseId,
    required String poNumber,
    required String receiverName,
    required String qualityNote,
    required List<Map<String, dynamic>> lines,
  }) => client.rpc(
    'complete_supplier_grn',
    params: {
      'p_purchase_id': purchaseId,
      'p_po_number': poNumber.trim(),
      'p_receiver_name': receiverName.trim(),
      'p_quality_note': qualityNote.trim(),
      'p_lines': lines,
    },
  );
}

typedef GrnLineCost = ({
  int totalUnits,
  int lineCostCents,
  double effectiveUnitCost,
  int? batchRetailCents,
  int? expectedBatchProfitCents,
});

/// One purchase line: paid packs plus FOC singles share the paid line cost.
GrnLineCost? getEffectiveUnitCost(Map<String, dynamic> line) {
  final purchase = line['purchase_item'];
  if (purchase is! Map) return null;
  final quantity = (purchase['quantity'] as num?)?.toInt();
  final unitsInside =
      (purchase['units_per_purchase_unit'] as num?)?.toInt() ?? 1;
  final free = (purchase['free_stock_units'] as num?)?.toInt() ?? 0;
  final costPerPurchase = (purchase['unit_cost'] as num?)?.toDouble();
  if (quantity == null ||
      quantity < 0 ||
      unitsInside <= 0 ||
      free < 0 ||
      costPerPurchase == null ||
      costPerPurchase < 0) {
    return null;
  }
  final totalUnits = quantity * unitsInside + free;
  if (totalUnits <= 0) return null;
  final lineCostCents =
      ((purchase['subtotal'] as num?)?.toDouble() ??
          quantity * costPerPurchase) *
      100;
  final exactCostCents = lineCostCents.round();
  final sellingPrice = (purchase['selling_price'] as num?)?.toDouble();
  final retailCents = sellingPrice == null
      ? null
      : (totalUnits * sellingPrice * 100).round();
  return (
    totalUnits: totalUnits,
    lineCostCents: exactCostCents,
    effectiveUnitCost: exactCostCents / 100 / totalUnits,
    batchRetailCents: retailCents,
    expectedBatchProfitCents: retailCents == null
        ? null
        : retailCents - exactCostCents,
  );
}
