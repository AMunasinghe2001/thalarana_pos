import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/data/app_data_sync.dart';
import '../../accounts/data/business_report.dart';

class GrnRepository {
  GrnRepository(this.client);
  final SupabaseClient client;

  Future<List<Map<String, dynamic>>> history({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final result = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += 500) {
      var query = client
          .from('goods_received_notes')
          .select(
            'id,grn_number,received_at,po_number,receiver_name,quality_note,purchase:supplier_purchases(purchase_number,supplier_invoice,supplier:suppliers(name))',
          );
      if (startDate != null) {
        query = query.gte('received_at', _colomboDayBoundary(startDate));
      }
      if (endDate != null) {
        final dayAfter = BusinessDate.date(
          endDate,
        ).add(const Duration(days: 1));
        query = query.lt('received_at', _colomboDayBoundary(dayAfter));
      }
      final page = await query
          .order('received_at', ascending: false)
          .order('id', ascending: false)
          .range(offset, offset + 499);
      result.addAll(page.map((row) => Map<String, dynamic>.from(row)));
      if (page.length < 500) break;
    }
    return result;
  }

  String _colomboDayBoundary(DateTime date) => DateTime.utc(
    date.year,
    date.month,
    date.day,
  ).subtract(const Duration(hours: 5, minutes: 30)).toIso8601String();

  Future<List<Map<String, dynamic>>> lines(String grnId) async {
    final rows = await client
        .from('goods_received_note_lines')
        .select(
          'received_quantity,accepted_quantity,damaged_quantity,short_quantity,batch_number,expiry_date,quality_status,quality_note,purchase_item:supplier_purchase_items(description,item_id,quantity,units_per_purchase_unit,free_stock_units,unit_cost,subtotal,selling_price,stock_units)',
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
  }) async {
    await client.rpc(
      'complete_supplier_grn',
      params: {
        'p_purchase_id': purchaseId,
        'p_po_number': poNumber.trim(),
        'p_receiver_name': receiverName.trim(),
        'p_quality_note': qualityNote.trim(),
        'p_lines': lines,
      },
    );
    AppDataSync.changed({AppDataArea.suppliers, AppDataArea.menu});
  }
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

/// A GRN's quality fields are annotations: the legacy write path does not
/// alter stock or invoice cost when damaged/short quantities are entered.
/// This estimate excludes those units from potential retail while retaining
/// the complete invoiced cost. It must not be used as current stock balance.
class GrnReportLine {
  GrnReportLine(Map<String, dynamic> line)
    : source = line,
      cost = getEffectiveUnitCost(line),
      sellable = _sellable(line),
      received = _int(line['received_quantity']),
      accepted = _int(line['accepted_quantity']),
      damaged = _int(line['damaged_quantity']),
      short = _int(line['short_quantity']),
      free = _int((line['purchase_item'] as Map?)?['free_stock_units']);

  final Map<String, dynamic> source;
  final GrnLineCost? cost;
  final bool sellable;
  final int received, accepted, damaged, short, free;

  static int _int(Object? value) => (value as num?)?.toInt() ?? 0;
  static bool _sellable(Map<String, dynamic> line) {
    final purchase = line['purchase_item'];
    if (purchase is! Map) return true; // Unknown is not proof of a supply.
    if (purchase['is_sellable'] is bool) return purchase['is_sellable'] as bool;
    return purchase['item_id'] != null;
  }

  String get itemName {
    final value = (source['purchase_item'] as Map?)?['description']
        ?.toString()
        .trim();
    return value == null || value.isEmpty ? 'Unnamed item' : value;
  }

  int get saleableUnits {
    if (source['quality_status']?.toString().toLowerCase() == 'rejected') {
      return 0;
    }
    final afterQuality = received - damaged - short;
    if (afterQuality <= 0) return 0;
    return accepted < afterQuality ? accepted : afterQuality;
  }

  int? get purchaseCostCents {
    if (cost != null) return cost!.lineCostCents;
    final subtotal = (source['purchase_item'] as Map?)?['subtotal'] as num?;
    return subtotal == null ? null : (subtotal.toDouble() * 100).round();
  }

  int? get expectedRetailCents {
    if (!sellable) return null;
    final price = (source['purchase_item'] as Map?)?['selling_price'] as num?;
    return price == null
        ? null
        : (saleableUnits * price.toDouble() * 100).round();
  }

  int? get expectedProfitCents {
    final retail = expectedRetailCents;
    final purchase = purchaseCostCents;
    return retail == null || purchase == null ? null : retail - purchase;
  }

  String get status {
    final raw = source['quality_status']?.toString().trim().toLowerCase();
    return switch (raw) {
      'accepted' => 'Accepted',
      'partial' => 'Partial',
      'rejected' => 'Rejected',
      null || '' => 'Not recorded',
      _ => '${raw[0].toUpperCase()}${raw.substring(1)}',
    };
  }
}

class GrnReportSummary {
  GrnReportSummary(List<GrnReportLine> lines)
    : received = lines.fold(0, (sum, line) => sum + line.received),
      accepted = lines.fold(0, (sum, line) => sum + line.accepted),
      damaged = lines.fold(0, (sum, line) => sum + line.damaged),
      short = lines.fold(0, (sum, line) => sum + line.short),
      free = lines.fold(0, (sum, line) => sum + line.free),
      saleable = lines
          .where((line) => line.sellable)
          .fold(0, (sum, line) => sum + line.saleableUnits),
      knownPurchaseCost = lines.fold(
        0,
        (sum, line) => sum + (line.purchaseCostCents ?? 0),
      ),
      supplyCost = lines
          .where((line) => !line.sellable)
          .fold(0, (sum, line) => sum + (line.purchaseCostCents ?? 0)),
      sellableRetail = lines
          .where((line) => line.sellable)
          .fold(0, (sum, line) => sum + (line.expectedRetailCents ?? 0)),
      sellableCost = lines
          .where((line) => line.sellable)
          .fold(0, (sum, line) => sum + (line.purchaseCostCents ?? 0)),
      missingCost = lines
          .where((line) => line.purchaseCostCents == null)
          .length,
      missingUnitCost = lines.where((line) => line.cost == null).length,
      missingSellableCost = lines
          .where((line) => line.sellable && line.purchaseCostCents == null)
          .length,
      missingPrice = lines
          .where((line) => line.sellable && line.expectedRetailCents == null)
          .length,
      supplies = lines.where((line) => !line.sellable).length;

  final int received, accepted, damaged, short, free, saleable;
  final int knownPurchaseCost, supplyCost, sellableRetail, sellableCost;
  final int missingCost,
      missingUnitCost,
      missingSellableCost,
      missingPrice,
      supplies;
  int? get sellableProfit => missingSellableCost > 0 || missingPrice > 0
      ? null
      : sellableRetail - sellableCost;
}
