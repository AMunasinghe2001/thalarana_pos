import 'package:supabase_flutter/supabase_flutter.dart';

enum AdminPinResult {
  accepted,
  incorrect,
  locked,
  invalidConfiguration,
  notConfigured,
  notAdmin,
}

enum AdminPinPolicyStatus { enabled, disabled, notAdmin, unavailable }

/// PIN verification is performed by PostgreSQL; this class holds no PIN value.
class AdminPinVerifier {
  AdminPinVerifier({
    SupabaseClient? client,
    String? Function()? pinProvider,
    DateTime Function()? clock,
  }) : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  int get remainingSeconds => 0; // The server owns lockout state.

  Future<AdminPinPolicyStatus> policyStatus() async {
    try {
      final enabled = await _client.rpc('admin_pin_enabled');
      return enabled == true
          ? AdminPinPolicyStatus.enabled
          : AdminPinPolicyStatus.disabled;
    } on PostgrestException catch (error) {
      if (error.message.toLowerCase().contains('admin account required')) {
        return AdminPinPolicyStatus.notAdmin;
      }
      return AdminPinPolicyStatus.unavailable;
    } catch (_) {
      return AdminPinPolicyStatus.unavailable;
    }
  }

  Future<AdminPinResult> verify(String entered) async {
    if (!RegExp(r'^\d{6}$').hasMatch(entered)) {
      return AdminPinResult.incorrect;
    }
    try {
      final accepted = await _client.rpc(
        'verify_admin_pin',
        params: {'p_pin': entered},
      );
      return accepted == true
          ? AdminPinResult.accepted
          : AdminPinResult.incorrect;
    } on PostgrestException catch (error) {
      if (error.message.toLowerCase().contains('admin_pin_not_configured')) {
        return AdminPinResult.notConfigured;
      }
      if (error.message.toLowerCase().contains('too many')) {
        return AdminPinResult.locked;
      }
      if (error.message.toLowerCase().contains('admin account required')) {
        return AdminPinResult.notAdmin;
      }
      return AdminPinResult.invalidConfiguration;
    } catch (_) {
      return AdminPinResult.invalidConfiguration;
    }
  }

  Future<bool> refreshActiveSession() async =>
      await _client.rpc('refresh_admin_pin_session') == true;
}

final adminPinVerifier = AdminPinVerifier();
