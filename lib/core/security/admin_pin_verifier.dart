import 'package:supabase_flutter/supabase_flutter.dart';

enum AdminPinResult {
  accepted,
  incorrect,
  locked,
  invalidConfiguration,
  notConfigured,
  alreadyConfigured,
  notAdmin,
}

/// PIN verification is performed by PostgreSQL; this class holds no PIN value.
class AdminPinVerifier {
  AdminPinVerifier({
    SupabaseClient? client,
    String? Function()? pinProvider,
    DateTime Function()? clock,
  }) : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  int get remainingSeconds => 0; // The server owns lockout state.

  Future<AdminPinResult> verify(String entered) async {
    if (!RegExp(r'^\d{4}$').hasMatch(entered)) {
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

  /// Initializes the PIN only when the backend has no PIN yet. The RPC itself
  /// enforces this condition and requires an authenticated Admin account.
  Future<AdminPinResult> configureInitialPin(String pin) async {
    try {
      await _client.rpc('set_admin_pin', params: {'p_pin': pin});
      return verify(pin);
    } on PostgrestException catch (error) {
      final message = error.message.toLowerCase();
      if (message.contains('admin account required')) {
        return AdminPinResult.notAdmin;
      }
      if (message.contains('verify the current admin pin')) {
        return AdminPinResult.alreadyConfigured;
      }
      return AdminPinResult.invalidConfiguration;
    } catch (_) {
      return AdminPinResult.invalidConfiguration;
    }
  }
}

final adminPinVerifier = AdminPinVerifier();
