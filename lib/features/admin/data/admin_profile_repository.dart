import 'package:supabase_flutter/supabase_flutter.dart';
import 'admin_profile_model.dart';

class AdminProfileRepository {
  AdminProfileRepository(this.client);
  final SupabaseClient client;

  Future<bool> adminPinEnabled() async {
    final result = await client.rpc('admin_pin_enabled');
    return result == true;
  }

  Future<void> disableAdminPin() async {
    await client.rpc('disable_admin_pin');
  }

  Future<void> saveAdminPin(String pin, {String? currentPin}) async {
    if (currentPin != null && currentPin.isNotEmpty) {
      final currentAccepted = await client.rpc(
        'verify_admin_pin',
        params: {'p_pin': currentPin},
      );
      if (currentAccepted != true) {
        throw StateError('The current Admin PIN is incorrect.');
      }
    }
    await client.rpc('set_admin_pin', params: {'p_pin': pin});
    final verified = await client.rpc(
      'verify_admin_pin',
      params: {'p_pin': pin},
    );
    if (verified != true) {
      throw StateError('The new Admin PIN could not be verified.');
    }
  }

  Future<AdminProfile> fetchProfile() async {
    try {
      final res = await client.rpc('get_admin_profile_safe');
      if (res is Map<String, dynamic>) {
        return AdminProfile.fromJson(res);
      }
    } catch (_) {}
    return const AdminProfile();
  }

  Future<AdminProfile> saveProfile(AdminProfile profile) async {
    // Setting the first PIN creates the short-lived verified Admin session
    // required by the protected profile-save RPC.
    if (profile.adminPin.trim().isNotEmpty) {
      await client.rpc(
        'set_admin_pin',
        params: {'p_pin': profile.adminPin.trim()},
      );
      final verified = await client.rpc(
        'verify_admin_pin',
        params: {'p_pin': profile.adminPin.trim()},
      );
      if (verified != true) {
        throw StateError('The new Admin PIN could not be verified.');
      }
    }
    final res = await client.rpc(
      'save_admin_profile_safe',
      params: {
        'p_restaurant_name': profile.restaurantName,
        'p_owner_name': profile.ownerName,
        'p_owner_email': profile.ownerEmail,
        'p_phone': profile.phone,
        'p_report_recipient_email': profile.reportRecipientEmail,
        'p_daily_report_enabled': profile.dailyReportEnabled,
        'p_daily_report_time': profile.dailyReportTime,
        'p_send_sales': profile.sendSales,
        'p_send_expenses': profile.sendExpenses,
        'p_send_inventory': profile.sendInventory,
        'p_customer_history_enabled': profile.customerHistoryEnabled,
        'p_low_stock_threshold': profile.lowStockThreshold,
        'p_expiry_warning_days': profile.expiryWarningDays,
        'p_supplier_credit_days': profile.supplierCreditDays,
        'p_default_order_type': profile.defaultOrderType,
        'p_default_payment_method': profile.defaultPaymentMethod,
        'p_ask_cash_tender': profile.askCashTender,
        'p_auto_print_kot': profile.autoPrintKot,
      },
    );
    if (res is Map<String, dynamic>) return AdminProfile.fromJson(res);
    return profile.copyWith(adminPin: '');
  }
}
