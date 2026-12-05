import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Preserves a recovery callback that may arrive before the login page mounts.
abstract final class PasswordRecoveryIntent {
  static const callbackUriPrefix = 'thalarana-pos://auth-callback';
  static StreamSubscription<AuthState>? _subscription;
  static bool pending = false;

  static void mark() => pending = true;

  static void observe(SupabaseClient client) {
    _subscription ??= client.auth.onAuthStateChange.listen((state) {
      if (state.event == AuthChangeEvent.passwordRecovery) {
        mark();
      }
    });
  }

  static bool take() {
    final wasPending = pending;
    pending = false;
    return wasPending;
  }

  static void clear() => pending = false;
}
