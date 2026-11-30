import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/data/app_data_sync.dart';
import '../../accounts/data/business_report.dart';

class SupplierRepository {
  SupplierRepository(this.client);
  final SupabaseClient client;

  Future<List<Map<String, dynamic>>> fetchSuppliers() async {
    final rows = await client.rpc('get_suppliers');
    return (rows as List).cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> fetchPurchases(
    String supplierId, {
    ReportRange? range,
  }) async {
    final rows = await client.rpc(
      'get_supplier_purchase_history',
      params: {
        'p_supplier_id': supplierId,
        'p_start': range == null ? null : BusinessDate.iso(range.start),
        'p_end': range == null ? null : BusinessDate.iso(range.end),
      },
    );
    return (rows as List).cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> fetchReturns(
    String supplierId, {
    ReportRange? range,
  }) async {
    final rows = await client.rpc(
      'get_supplier_return_history',
      params: {
        'p_supplier_id': supplierId,
        'p_start': range == null ? null : BusinessDate.iso(range.start),
        'p_end': range == null ? null : BusinessDate.iso(range.end),
      },
    );
    return (rows as List).cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> fetchReturnableStock(
    String supplierId,
  ) async {
    final rows = await client.rpc(
      'get_supplier_returnable_stock',
      params: {'p_supplier_id': supplierId},
    );
    return (rows as List).cast<Map<String, dynamic>>();
  }

  Future<int> fetchPendingReturnCredit(String supplierId) async {
    try {
      final cents = await client.rpc(
        'get_supplier_pending_return_credit',
        params: {'p_supplier_id': supplierId},
      );
      return (cents as num?)?.toInt() ?? 0;
    } on PostgrestException catch (error) {
      if (error.code != 'PGRST202') rethrow;
      throw StateError(
        'Supplier return-credit setup is missing. Run the latest '
        'supabase/supplier_returns.sql in Supabase SQL Editor.',
      );
    }
  }

  Future<List<Map<String, dynamic>>> fetchPendingReturnItems(
    String supplierId,
  ) async {
    try {
      final rows = await client.rpc(
        'get_supplier_pending_return_items',
        params: {'p_supplier_id': supplierId},
      );
      return (rows as List).cast<Map<String, dynamic>>();
    } on PostgrestException catch (error) {
      if (error.code != 'PGRST202') rethrow;
      throw StateError(
        'Supplier return-item setup is missing. Run the latest '
        'supabase/supplier_returns.sql in Supabase SQL Editor.',
      );
    }
  }

  Future<String> saveSupplier({
    String? id,
    required String name,
    String contactName = '',
    String phone = '',
    String email = '',
    String address = '',
    String note = '',
  }) async {
    final savedId = await client.rpc(
      'save_supplier',
      params: {
        'p_id': id,
        'p_name': name.trim(),
        'p_contact_name': contactName.trim(),
        'p_phone': phone.trim(),
        'p_email': email.trim(),
        'p_address': address.trim(),
        'p_note': note.trim(),
      },
    );
    AppDataSync.changed({AppDataArea.suppliers});
    return savedId as String;
  }

  Future<void> setSupplierActive(String id, bool active) async {
    await client.rpc(
      'set_supplier_active',
      params: {'p_id': id, 'p_active': active},
    );
    AppDataSync.changed({AppDataArea.suppliers});
  }

  Future<String> recordPurchase({
    required String clientPurchaseId,
    required String supplierId,
    required DateTime purchaseDate,
    required String invoiceReference,
    required String note,
    required List<Map<String, dynamic>> lines,
  }) async {
    try {
      final purchaseId = await client.rpc(
        'record_supplier_purchase',
        params: {
          'p_client_purchase_id': clientPurchaseId,
          'p_supplier_id': supplierId,
          'p_purchase_date': _date(purchaseDate),
          'p_supplier_invoice': invoiceReference.trim(),
          'p_note': note.trim(),
          'p_lines': lines,
        },
      );
      AppDataSync.changed({
        AppDataArea.suppliers,
        AppDataArea.accounts,
        AppDataArea.menu,
      });
      return purchaseId as String;
    } on PostgrestException catch (error) {
      if (error.code != 'PGRST202') rethrow;
      throw StateError(
        'Supplier stock conversion is not installed. Run '
        'supabase/supplier_purchase_stock_conversion.sql in Supabase.',
      );
    }
  }

  Future<void> recordPayment({
    required String purchaseId,
    required int amountCents,
    required String paymentMethod,
    required DateTime paymentDate,
    required String note,
  }) async {
    await client.rpc(
      'record_supplier_payment',
      params: {
        'p_purchase_id': purchaseId,
        'p_amount_cents': amountCents,
        'p_payment_method': paymentMethod,
        'p_payment_date': _date(paymentDate),
        'p_note': note.trim(),
      },
    );
    AppDataSync.changed({AppDataArea.suppliers, AppDataArea.accounts});
  }

  Future<void> recordReturn({
    required String clientReturnId,
    required String purchaseId,
    required DateTime returnDate,
    required String note,
    required List<Map<String, dynamic>> lines,
  }) async {
    try {
      await client.rpc(
        'record_supplier_return',
        params: {
          'p_client_return_id': clientReturnId,
          'p_purchase_id': purchaseId,
          'p_return_date': _date(returnDate),
          'p_note': note.trim(),
          'p_lines': lines,
        },
      );
    } on PostgrestException catch (error) {
      if (error.code != 'PGRST202') rethrow;
      throw StateError(
        'Supplier returns are not installed. Run '
        'supabase/supplier_returns.sql in Supabase.',
      );
    }
    AppDataSync.changed({AppDataArea.suppliers, AppDataArea.menu});
  }

  Future<void> recordStockReturn({
    required String clientReturnId,
    required String supplierId,
    required DateTime returnDate,
    required String note,
    required List<Map<String, dynamic>> lines,
  }) async {
    try {
      await client.rpc(
        'record_supplier_stock_return',
        params: {
          'p_client_return_id': clientReturnId,
          'p_supplier_id': supplierId,
          'p_return_date': _date(returnDate),
          'p_note': note.trim(),
          'p_lines': lines,
        },
      );
    } on PostgrestException catch (error) {
      if (error.code != 'PGRST202') rethrow;
      throw StateError(
        'Supplier stock returns are not installed. Run '
        'supabase/supplier_returns.sql in Supabase.',
      );
    }
    AppDataSync.changed({AppDataArea.suppliers, AppDataArea.menu});
  }

  String _date(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}
