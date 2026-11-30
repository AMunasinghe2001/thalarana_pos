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
          'received_quantity,accepted_quantity,damaged_quantity,short_quantity,batch_number,expiry_date,quality_status,quality_note,purchase_item:supplier_purchase_items(description,unit_cost)',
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
