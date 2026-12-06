import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/data/app_data_sync.dart';
import '../../../core/data/paged_fetch.dart';
import '../../accounts/data/business_report.dart';
import '../../pos/data/repositories/unpaid_bill_repository.dart';

class PastOrder {
  PastOrder.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String,
      number = (row['order_number'] as num).toInt(),
      createdAt = DateTime.parse(row['created_at'] as String).toUtc(),
      type = row['order_type'] as String? ?? 'other',
      payment = row['payment_method'] as String? ?? 'other',
      isUnpaid = row['is_unpaid'] == true,
      totalCents = (row['total_cents'] as num).toInt(),
      discountCents = (row['discount_cents'] as num).toInt(),
      cashReceivedCents = (row['cash_received_cents'] as num?)?.toInt(),
      invoiceNumber = row['invoice_number'] as String?,
      customerName = row['customer_name'] as String?,
      customerContact = row['customer_contact'] as String?,
      dueDate = row['due_date'] as String?,
      invoiceNote = row['invoice_note'] as String?;
  final String id, type, payment;
  final bool isUnpaid;
  final DateTime createdAt;
  final int number, totalCents, discountCents;
  final int? cashReceivedCents;
  final String? invoiceNumber,
      customerName,
      customerContact,
      dueDate,
      invoiceNote;
  int? get changeCents =>
      cashReceivedCents == null ? null : cashReceivedCents! - totalCents;
  bool get isPendingSync => number < 0;
  String get displayInvoiceNumber {
    final year = createdAt.add(const Duration(hours: 5, minutes: 30)).year;
    return 'INV-$year-${number.toString().padLeft(4, '0')}';
  }

  bool get isCustomerInvoice => invoiceNumber != null;

  String get displayNumber =>
      isPendingSync ? 'LOCAL-${number.abs()}' : '#$number';
}

class PastOrderLine {
  PastOrderLine.fromJson(Map<String, dynamic> row)
    : itemId = row['item_id'] as String?,
      stockBatchId = row['stock_batch_id'] as String?,
      name = row['name'] as String,
      quantity = (row['quantity'] as num).toInt(),
      unitCents = (row['unit_price_cents'] as num).toInt(),
      subtotalCents = (row['subtotal_cents'] as num).toInt(),
      nameIsSnapshot = row['name_is_snapshot'] as bool,
      modifiers = List.unmodifiable(
        ((row['modifiers'] as List?) ?? const []).map(
          (m) => ReceiptModifier.fromJson(m as Map<String, dynamic>),
        ),
      );
  final String name;
  final String? itemId;
  final String? stockBatchId;
  final int quantity, unitCents, subtotalCents;
  final bool nameIsSnapshot;
  final List<ReceiptModifier> modifiers;
  int get modifierUnitCents =>
      modifiers.fold(0, (sum, m) => sum + m.unitCents * m.quantity);
  // Older receipts stored extra quantity per dish. New receipts store total
  // extra portions independently from dish quantity.
  bool get modifiersArePerItem =>
      quantity > 1 &&
      subtotalCents == quantity * (unitCents + modifierUnitCents);
  int effectiveModifierQuantity(ReceiptModifier modifier) =>
      modifier.quantity * (modifiersArePerItem ? quantity : 1);
}

class ReceiptModifier {
  const ReceiptModifier({
    required this.id,
    required this.name,
    required this.quantity,
    required this.unitCents,
  });
  final String? id;
  final String name;
  final int quantity, unitCents;
  factory ReceiptModifier.fromJson(Map<String, dynamic> json) =>
      ReceiptModifier(
        id: json['modifier_id'] as String?,
        name: json['name'] as String? ?? 'Extra',
        quantity: (json['quantity'] as num).toInt(),
        unitCents: ((json['unit_price'] as num).toDouble() * 100).round(),
      );
}

class OrderReceipt {
  OrderReceipt.fromJson(Map<String, dynamic> row)
    : order = PastOrder.fromJson(row),
      lines = List.unmodifiable(
        (row['lines'] as List).map(
          (l) => PastOrderLine.fromJson(l as Map<String, dynamic>),
        ),
      );
  final PastOrder order;
  final List<PastOrderLine> lines;
  int get subtotalCents =>
      lines.fold(0, (sum, line) => sum + line.subtotalCents);
  bool get hasLegacyNames => lines.any((l) => !l.nameIsSnapshot);
  bool get canReprint =>
      lines.isNotEmpty &&
      order.discountCents >= 0 &&
      order.totalCents >= 0 &&
      (order.cashReceivedCents == null ||
          (order.payment == 'cash' &&
              order.cashReceivedCents! >= order.totalCents)) &&
      subtotalCents == order.totalCents + order.discountCents &&
      lines.every(
        (l) =>
            l.quantity > 0 &&
            l.unitCents >= 0 &&
            (l.subtotalCents ==
                    l.quantity * l.unitCents + l.modifierUnitCents ||
                l.subtotalCents ==
                    l.quantity * (l.unitCents + l.modifierUnitCents)) &&
            l.name != '[Item unavailable]',
      );
}

class HistoryFilter {
  const HistoryFilter({
    required this.range,
    this.search = '',
    this.type,
    this.unpaidOnly = false,
    this.paidOnly = false,
    this.invoiceOnly = false,
    this.allUnpaidDates = false,
  });
  final ReportRange range;
  final String search;
  final String? type;
  final bool unpaidOnly;
  final bool paidOnly;
  final bool invoiceOnly;
  final bool allUnpaidDates;
}

class HistoryPage {
  HistoryPage(this.orders, this.hasMore);
  HistoryPage.fromJson(Map<String, dynamic> data)
    : orders = List.unmodifiable(
        (data['orders'] as List).map(
          (r) => PastOrder.fromJson(r as Map<String, dynamic>),
        ),
      ),
      hasMore = data['has_more'] as bool;
  final List<PastOrder> orders;
  final bool hasMore;
}

class OrderHistoryRepository {
  OrderHistoryRepository(this.client);
  final SupabaseClient client;
  Future<UnpaidBillsSummary> unpaidSummary() =>
      UnpaidBillRepository(client).pendingSummary();

  Future<HistoryPage> fetch(HistoryFilter filter, {PastOrder? before}) async {
    final paidJson = filter.unpaidOnly
        ? <String, dynamic>{'orders': <dynamic>[], 'has_more': false}
        : Map<String, dynamic>.from(
            await client.rpc(
                  'get_order_history',
                  params: {
                    'p_start': BusinessDate.iso(filter.range.start),
                    'p_end': BusinessDate.iso(filter.range.end),
                    'p_search': filter.search.trim(),
                    'p_type': filter.type,
                    'p_limit': 25,
                    if (before != null)
                      'p_before_created_at': before.createdAt.toIso8601String(),
                    if (before != null) 'p_before_id': before.id,
                  },
                )
                as Map,
          );
    final paidRows = (paidJson['orders'] as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    final paidInvoices = await _invoicesFor(
      orderNumbers: paidRows
          .map((row) => (row['order_number'] as num).toInt())
          .toList(),
    );
    final paid = HistoryPage.fromJson({
      ...paidJson,
      'orders': paidRows.map((row) {
        final invoice = paidInvoices['order:${row['order_number']}'];
        return invoice == null ? row : {...row, ...invoice};
      }).toList(),
    });
    if (before != null) {
      if (!filter.invoiceOnly) return paid;
      return HistoryPage(
        List.unmodifiable(
          paid.orders.where((order) => order.isCustomerInvoice),
        ),
        paid.hasMore,
      );
    }
    const offset = Duration(hours: 5, minutes: 30);
    final start = DateTime.utc(
      filter.range.start.year,
      filter.range.start.month,
      filter.range.start.day,
    ).subtract(offset);
    final end = DateTime.utc(
      filter.range.end.year,
      filter.range.end.month,
      filter.range.end.day + 1,
    ).subtract(offset);
    final rows = filter.paidOnly
        ? <Map<String, dynamic>>[]
        : await fetchAllPages((from, to) async {
            var query = client.from('unpaid_bills').select();
            if (!filter.allUnpaidDates) {
              query = query
                  .gte('created_at', start.toIso8601String())
                  .lt('created_at', end.toIso8601String());
            }
            if (filter.type != null) {
              query = query.eq('order_type', filter.type!);
            }
            final page = await query
                .order('created_at', ascending: false)
                .order('id', ascending: false)
                .range(from, to);
            return page.map((row) => Map<String, dynamic>.from(row)).toList();
          });
    final unpaidInvoices = await _invoicesFor(
      billIds: rows.map((row) => row['id'] as String).toList(),
    );
    final search = filter.search.trim().toLowerCase();
    final unpaid = rows
        .where(
          (row) =>
              search.isEmpty ||
              (row['order_number'] as num).toString() == search ||
              'INV-${DateTime.parse(row['created_at'] as String).toUtc().add(const Duration(hours: 5, minutes: 30)).year}-${(row['order_number'] as num).toInt().toString().padLeft(4, '0')}'
                  .toLowerCase()
                  .contains(search) ||
              (row['id'] as String).toLowerCase().contains(search) ||
              (row['order_type'] as String).toLowerCase().contains(search),
        )
        .map((row) {
          final invoice = unpaidInvoices['bill:${row['id']}'];
          return PastOrder.fromJson({
            ...row,
            if (invoice != null) ...invoice,
            'payment_method': 'unpaid',
            'is_unpaid': true,
            'total_cents': ((row['total_amount'] as num).toDouble() * 100)
                .round(),
            'discount_cents': ((row['discount_amount'] as num).toDouble() * 100)
                .round(),
          });
        })
        .toList();
    final combined = [...paid.orders, ...unpaid]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final visible = filter.invoiceOnly
        ? combined.where((order) => order.isCustomerInvoice)
        : combined;
    return HistoryPage(List.unmodifiable(visible), paid.hasMore);
  }

  Future<Map<String, Map<String, dynamic>>> _invoicesFor({
    List<int> orderNumbers = const [],
    List<String> billIds = const [],
  }) async {
    try {
      final rows = await fetchAllPages((from, to) async {
        var query = client
            .from('customer_invoices')
            .select(
              'invoice_number, order_number, unpaid_bill_id, customer_name, customer_contact, due_date, invoice_note',
            );
        if (orderNumbers.isNotEmpty) {
          query = query.inFilter('order_number', orderNumbers);
        } else if (billIds.isNotEmpty) {
          query = query.inFilter('unpaid_bill_id', billIds);
        } else {
          return <Map<String, dynamic>>[];
        }
        final page = await query.range(from, to);
        return page.map((row) => Map<String, dynamic>.from(row)).toList();
      });
      return {
        for (final row in rows)
          (row['unpaid_bill_id'] == null
              ? 'order:${row['order_number']}'
              : 'bill:${row['unpaid_bill_id']}'): {
            'invoice_number': row['invoice_number'],
            'customer_name': row['customer_name'],
            'customer_contact': row['customer_contact'],
            'due_date': row['due_date'],
            'invoice_note': row['invoice_note'],
          },
      };
    } catch (_) {
      // Keep ordinary order history available before the invoice migration.
      return const <String, Map<String, dynamic>>{};
    }
  }

  Future<Map<String, dynamic>?> unpaidBill(String id) async {
    final row = await client
        .from('unpaid_bills')
        .select()
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  Future<List<Map<String, dynamic>>> unpaidEdits(int number) async {
    final rows = await client
        .from('unpaid_bill_edits')
        .select()
        .eq('order_number', number)
        .order('changed_at');
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<List<Map<String, dynamic>>> paidCorrections(
    String orderId,
    OrderReceipt current,
  ) async {
    final rows = await client
        .from('order_corrections')
        .select('corrected_at, previous_receipt')
        .eq('order_id', orderId)
        .order('corrected_at');
    Map<String, dynamic> state(Map<String, dynamic> receipt) => {
      'display_items': (receipt['lines'] as List).map((raw) {
        final line = raw as Map<String, dynamic>;
        return {
          'name': line['name'],
          'quantity': line['quantity'],
          'modifiers': line['modifiers'] ?? const [],
        };
      }).toList(),
      'discount_amount': (receipt['discount_cents'] as num).toDouble() / 100,
      'total_amount': (receipt['total_cents'] as num).toDouble() / 100,
    };
    final latest = <String, dynamic>{
      'lines': current.lines
          .map(
            (line) => {
              'name': line.name,
              'quantity': line.quantity,
              'modifiers': line.modifiers
                  .map((m) => {'name': m.name, 'quantity': m.quantity})
                  .toList(),
            },
          )
          .toList(),
      'discount_cents': current.order.discountCents,
      'total_cents': current.order.totalCents,
    };
    return [
      for (var i = 0; i < rows.length; i++)
        {
          'changed_at': rows[i]['corrected_at'],
          'previous_state': state(
            Map<String, dynamic>.from(rows[i]['previous_receipt'] as Map),
          ),
          'updated_state': state(
            i + 1 < rows.length
                ? Map<String, dynamic>.from(
                    rows[i + 1]['previous_receipt'] as Map,
                  )
                : latest,
          ),
        },
    ];
  }

  Future<OrderReceipt> receipt({String? id, int? number}) async {
    if ((id == null) == (number == null)) {
      throw ArgumentError('Supply an order ID or number');
    }
    final data = await client.rpc(
      'get_order_receipt',
      params: {'p_order_id': ?id, 'p_order_number': ?number},
    );
    final row = Map<String, dynamic>.from(data as Map);
    try {
      final orderId = row['id'] as String;
      final invoice = await client
          .from('customer_invoices')
          .select(
            'invoice_number, customer_name, customer_contact, due_date, invoice_note',
          )
          .eq('order_id', orderId)
          .maybeSingle();
      if (invoice != null) row.addAll(Map<String, dynamic>.from(invoice));
    } catch (_) {
      // Keep standard receipts readable before the invoice migration is applied.
    }
    return OrderReceipt.fromJson(row);
  }

  Future<int> voidOrder({
    required String orderId,
    required String reason,
    required bool restockTrackedStock,
  }) async {
    final number = await client.rpc(
      'void_issued_order',
      params: {
        'p_order_id': orderId,
        'p_reason': reason.trim(),
        'p_restock_tracked_stock': restockTrackedStock,
      },
    );
    AppDataSync.changed({
      AppDataArea.orders,
      AppDataArea.accounts,
      AppDataArea.menu,
    });
    return (number as num).toInt();
  }
}

String historyError(Object error) {
  if (error is PostgrestException) {
    if (['PGRST202', '42703', '42P01'].contains(error.code)) {
      return 'Order history setup is missing. Apply the updated checkout_order.sql and order_history.sql in Supabase.';
    }
    if (error.code == '42501') {
      return 'Receipt read access is denied. Check Supabase orders/order_items SELECT policies.';
    }
    return error.message;
  }
  return 'Could not load order history. Check your connection and retry.';
}
