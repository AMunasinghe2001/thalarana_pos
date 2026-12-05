import 'package:supabase_flutter/supabase_flutter.dart';

enum AdminPinResult {
  accepted,
  incorrect,
  locked,
  invalidConfiguration,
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
}

final adminPinVerifier = AdminPinVerifier();
