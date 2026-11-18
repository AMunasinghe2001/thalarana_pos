import 'package:flutter_dotenv/flutter_dotenv.dart';

enum AdminPinResult { accepted, incorrect, locked, invalidConfiguration }

/// Local UI access gate only. Backend authorization must still use Supabase RLS.
class AdminPinVerifier {
  AdminPinVerifier({required this.pinProvider, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final String? Function() pinProvider;
  final DateTime Function() _clock;
  int _failures = 0;
  DateTime? _lockedUntil;
  int get remainingSeconds {
    final remaining = _lockedUntil?.difference(_clock()).inMilliseconds ?? 0;
    return remaining <= 0 ? 0 : (remaining / 1000).ceil();
  }

  AdminPinResult verify(String entered) {
    if (remainingSeconds > 0) return AdminPinResult.locked;
    if (_lockedUntil != null) {
      _lockedUntil = null;
      _failures = 0;
    }
    final expected = pinProvider()?.trim();
    if (expected == null || !RegExp(r'^\d{4}$').hasMatch(expected)) {
      return AdminPinResult.invalidConfiguration;
    }
    if (entered == expected) {
      _failures = 0;
      return AdminPinResult.accepted;
    }
    _failures++;
    if (_failures >= 5) {
      _lockedUntil = _clock().add(const Duration(seconds: 30));
      return AdminPinResult.locked;
    }
    return AdminPinResult.incorrect;
  }
}

final adminPinVerifier = AdminPinVerifier(
  pinProvider: () {
    // Default for initial setup; an explicitly malformed setting fails closed.
    return dotenv.isInitialized ? dotenv.env['ADMIN_PIN'] ?? '1234' : '1234';
  },
);
