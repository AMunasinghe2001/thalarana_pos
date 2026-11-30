import 'package:supabase_flutter/supabase_flutter.dart';
import 'admin_profile_model.dart';

class AdminProfileRepository {
  AdminProfileRepository(this.client);
  final SupabaseClient client;

  Future<AdminProfile> fetchProfile() async {
    try {
      final res = await client.rpc('get_admin_profile');
      if (res is Map<String, dynamic>) {
        return AdminProfile.fromJson(res);
      }
    } catch (_) {
      // Fallback: direct table select if RPC isn't deployed yet
      try {
        final rows = await client.from('admin_profile').select().limit(1);
        if (rows.isNotEmpty) {
          return AdminProfile.fromJson(rows.first);
        }
      } catch (_) {}
    }
    return const AdminProfile();
  }

  Future<AdminProfile> saveProfile(AdminProfile profile) async {
    try {
      final res = await client.rpc(
        'save_admin_profile',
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
          'p_resend_api_key': profile.resendApiKey,
        },
      );
      if (res is Map<String, dynamic>) {
        return AdminProfile.fromJson(res);
      }
    } catch (_) {
      // Fallback direct upsert
      try {
        final existing = await client
            .from('admin_profile')
            .select('id')
            .limit(1);
        if (existing.isNotEmpty) {
          final id = existing.first['id'];
          final updated = await client
              .from('admin_profile')
              .update(profile.toJson())
              .eq('id', id)
              .select()
              .single();
          return AdminProfile.fromJson(updated);
        } else {
          final inserted = await client
              .from('admin_profile')
              .insert(profile.toJson())
              .select()
              .single();
          return AdminProfile.fromJson(inserted);
        }
      } catch (_) {}
    }
    return profile;
  }
}
