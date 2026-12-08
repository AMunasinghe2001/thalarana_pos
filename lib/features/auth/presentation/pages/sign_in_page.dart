import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' show ImageFilter;
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../pos/presentation/pages/pos_page.dart';
import '../../../../core/widgets/restaurant_logo.dart';

const _ink = Color(0xFF26362E);
const _orange = Color(0xFFC65316);
const _cream = Color(0xFFF7F5EF);
const _resendCooldownSeconds = 60;
const _authFieldTextStyle = TextStyle(color: _ink, fontSize: 15);

class SignInPage extends StatefulWidget {
  const SignInPage({super.key});
  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _displayName = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _otp = TextEditingController();
  bool _creatingAccount = false;
  bool _passwordLogin = true;
  bool _otpPending = false;
  bool _setNewPasswordPending = false;
  bool _otpIsSignup = false;
  bool _otpIsPasswordReset = false;
  String _pendingEmail = '';
  String? _otpError;
  int _resendSeconds = 0;
  DateTime? _resendDeadline;
  Timer? _resendTimer;
  bool _hidden = true;
  bool _newPasswordHidden = true;
  bool _confirmNewPasswordHidden = true;
  bool _busy = false;
  DateTime? _resetCooldownDeadline;
  Timer? _resetCooldownTimer;
  int _resetCooldownSeconds = 0;
  static const _registeredEmailsKey = 'verified_signup_emails';
  static const _passwordHistoryPrefix = 'password_history_v1_';
  final Set<String> _registeredEmails = {};
  bool _registeredEmail = false;

  String _normalizedEmail(String email) => email.trim().toLowerCase();
  bool get _showRegisteredSignupNotice =>
      _creatingAccount && !_otpPending && _registeredEmail;

  @override
  void initState() {
    super.initState();
    _email.addListener(_syncRegisteredEmailState);
    _loadRegisteredEmails();
  }

  Future<void> _loadRegisteredEmails() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _registeredEmails.addAll(
        (prefs.getStringList(_registeredEmailsKey) ?? []).map(_normalizedEmail),
      );
      _syncRegisteredEmailState();
    } catch (_) {
      // This local hint is best-effort and never affects Supabase Auth.
    }
  }

  void _syncRegisteredEmailState() {
    if (!mounted) return;
    final registered = _registeredEmails.contains(
      _normalizedEmail(_email.text),
    );
    if (_registeredEmail != registered) {
      setState(() => _registeredEmail = registered);
    }
  }

  Future<void> _rememberRegisteredEmail(String email) async {
    final normalized = _normalizedEmail(email);
    _registeredEmails.add(normalized);
    if (mounted) {
      setState(() {
        _registeredEmail = _normalizedEmail(_email.text) == normalized;
      });
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _registeredEmailsKey,
        _registeredEmails.toList(growable: false),
      );
    } catch (_) {
      // Keep the in-memory hint if local persistence is unavailable.
    }
  }

  String _passwordHistoryKey(String userId, String suffix) =>
      '$_passwordHistoryPrefix${userId}_$suffix';

  Future<String> _passwordHistorySalt(
    SharedPreferences preferences,
    String userId,
  ) async {
    final saltKey = _passwordHistoryKey(userId, 'salt');
    final existingSalt = preferences.getString(saltKey);
    if (existingSalt != null) return existingSalt;

    final random = Random.secure();
    final salt = base64UrlEncode(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    if (!await preferences.setString(saltKey, salt)) {
      throw StateError('Could not save password history salt.');
    }
    return salt;
  }

  String _passwordDigest(String salt, String password) =>
      sha256.convert(utf8.encode('$salt:$password')).toString();

  Future<bool> _wasPasswordRecentlyUsed(String password) async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Password reset session is unavailable.');
    }
    final preferences = await SharedPreferences.getInstance();
    final salt = preferences.getString(_passwordHistoryKey(userId, 'salt'));
    if (salt == null) return false;
    final hashes =
        preferences.getStringList(_passwordHistoryKey(userId, 'hashes')) ??
        const <String>[];
    return hashes.contains(_passwordDigest(salt, password));
  }

  Future<void> _recordUsedPassword(String password) async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Signed-in account is unavailable.');
    }
    final preferences = await SharedPreferences.getInstance();
    final salt = await _passwordHistorySalt(preferences, userId);
    final hashesKey = _passwordHistoryKey(userId, 'hashes');
    final hashes = preferences.getStringList(hashesKey) ?? <String>[];
    final digest = _passwordDigest(salt, password);
    hashes.remove(digest);
    hashes.insert(0, digest);
    if (hashes.length > 3) hashes.removeRange(3, hashes.length);
    if (!await preferences.setStringList(hashesKey, hashes)) {
      throw StateError('Could not save password history.');
    }
  }

  void _switchToSignIn() {
    _form.currentState?.reset();
    setState(() {
      _creatingAccount = false;
      _passwordLogin = true;
      _password.clear();
      _confirmPassword.clear();
    });
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _resetCooldownTimer?.cancel();
    _email.dispose();
    _displayName.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _otp.dispose();
    super.dispose();
  }

  Future<void> _completePasswordReset() async {
    if (_busy) return;
    if (!_form.currentState!.validate()) return;
    final password = _password.text;
    if (!RegExp(r'^(?=.*[A-Za-z])(?=.*\d).{8,}$').hasMatch(password)) {
      _message('Use at least 8 characters, including a letter and a number.');
      return;
    }
    if (password != _confirmPassword.text) {
      _message('The passwords do not match.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    var checkingPasswordHistory = true;
    try {
      final recentlyUsed = await _wasPasswordRecentlyUsed(password);
      checkingPasswordHistory = false;
      if (!mounted) return;
      if (recentlyUsed) {
        _message(
          'You used this password recently. Choose a different new password.',
        );
        return;
      }
      final client = Supabase.instance.client;
      await client.auth.updateUser(UserAttributes(password: password));
      try {
        await _recordUsedPassword(password);
      } catch (_) {
        // The Auth update already succeeded; don't leave the recovery session open.
      }
      try {
        await client.auth.signOut(scope: SignOutScope.local);
      } catch (_) {
        // Password reset succeeded; sign out locally when possible.
      }
      if (!mounted) return;
      setState(() {
        _setNewPasswordPending = false;
        _otpPending = false;
        _otpIsPasswordReset = false;
        _passwordLogin = true;
        _password.clear();
        _confirmPassword.clear();
        _otp.clear();
      });
      _message('Password updated. Sign in with your new password.');
    } on AuthException catch (error) {
      _message(error.message);
    } catch (_) {
      _message(
        checkingPasswordHistory
            ? 'Could not check password history. Please try again.'
            : 'Could not update the password. Request a new reset code.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancelPasswordReset() async {
    try {
      await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _setNewPasswordPending = false;
      _otpPending = false;
      _otpIsPasswordReset = false;
      _cancelResendCooldown();
      _password.clear();
      _confirmPassword.clear();
      _otp.clear();
    });
  }

  void _startResendCooldown() {
    _resendTimer?.cancel();
    _resendDeadline = DateTime.now().add(
      const Duration(seconds: _resendCooldownSeconds),
    );
    setState(() => _resendSeconds = _resendCooldownSeconds);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final remaining = _resendDeadline!
          .difference(DateTime.now())
          .inSeconds
          .clamp(0, _resendCooldownSeconds)
          .toInt();
      if (remaining == 0) {
        timer.cancel();
        _resendTimer = null;
        _resendDeadline = null;
      }
      setState(() => _resendSeconds = remaining);
    });
  }

  void _cancelResendCooldown() {
    _resendTimer?.cancel();
    _resendTimer = null;
    _resendDeadline = null;
    _resendSeconds = 0;
  }

  int get _cooldownRemaining => _resendDeadline == null
      ? 0
      : _resendDeadline!
            .difference(DateTime.now())
            .inSeconds
            .clamp(0, _resendCooldownSeconds)
            .toInt();

  String _formatCountdown(int seconds) => '${seconds}s';

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeOutCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, .08),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: Text(message, key: ValueKey(message)),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _friendlyAuthError(
    AuthException error, {
    bool registrationAttempt = false,
    bool otpLoginAttempt = false,
  }) {
    final message = error.message;
    final normalized = message.toLowerCase();
    if (error.code == 'over_email_send_rate_limit' ||
        normalized.contains('email rate limit exceeded') ||
        normalized.contains('over_email_send_rate_limit')) {
      return 'Email sending is temporarily limited by the auth email provider. Please wait and try again. For reliable delivery, configure custom SMTP in Supabase Auth.';
    }
    if (otpLoginAttempt &&
        (normalized.contains('signups not allowed for otp') ||
            normalized.contains('user not found') ||
            normalized.contains('no user found'))) {
      return 'No account was found for this email. Choose “Create an account” first.';
    }
    if (registrationAttempt &&
        (normalized.contains('signup is disabled') ||
            normalized.contains('signups are disabled') ||
            normalized.contains('signups not allowed for this instance'))) {
      return 'New account registration is disabled for this project. Enable email sign-ups in Supabase Auth, then create the first account.';
    }
    if (!registrationAttempt &&
        normalized.contains('invalid login credentials')) {
      return 'Email or password is incorrect. If this is the first account after setup, choose “Create an account”.';
    }
    return message;
  }

  Future<void> _tryBootstrapFirstAdmin(SupabaseClient client) async {
    try {
      await client.rpc('bootstrap_first_admin');
    } catch (_) {
      // Existing staff and sign-in flows must keep working when the one-time
      // onboarding RPC is unavailable or this account is not eligible.
    }
  }

  Future<void> _signIn() async {
    if (_showRegisteredSignupNotice) {
      _message('This email is already registered. Please sign in instead.');
      _switchToSignIn();
      return;
    }
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final client = Supabase.instance.client;
      final email = _email.text.trim();
      if (_creatingAccount) {
        await client.auth.signInWithOtp(
          email: email,
          shouldCreateUser: true,
          data: _displayName.text.trim().isEmpty
              ? null
              : {'display_name': _displayName.text.trim()},
        );
        if (!mounted) return;
        setState(() {
          _otpPending = true;
          _otpIsSignup = true;
          _otpError = null;
          _pendingEmail = email;
          _otp.clear();
        });
        _startResendCooldown();
        _message('Enter the 6–8 digit verification code sent to $email.');
        return;
      }

      if (_passwordLogin) {
        await client.auth.signInWithPassword(
          email: email,
          password: _password.text,
        );
        if (!mounted) return;
        try {
          await _recordUsedPassword(_password.text);
        } catch (_) {
          // Password history is best-effort and must not block a valid sign-in.
        }
        if (!mounted) return;
        await _tryBootstrapFirstAdmin(client);
        if (!mounted) return;
        final role = await client.rpc('current_staff_role');
        if (!mounted) return;
        if (role != 'admin' && role != 'cashier') {
          await client.auth.signOut();
          _message(
            'This account has not been assigned an Admin or Cashier role.',
          );
          return;
        }
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const PosPage()),
        );
        return;
      }

      await client.auth.signInWithOtp(email: email, shouldCreateUser: false);
      if (!mounted) return;
      setState(() {
        _otpPending = true;
        _otpIsSignup = false;
        _otpError = null;
        _pendingEmail = email;
        _otp.clear();
      });
      _startResendCooldown();
      _message('Enter the 6–8 digit login code sent to $email.');
    } on AuthException catch (e) {
      _message(
        _friendlyAuthError(
          e,
          registrationAttempt: _creatingAccount,
          otpLoginAttempt: !_creatingAccount && !_passwordLogin,
        ),
      );
    } catch (_) {
      _message('Unable to continue. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyOtp() async {
    if (_busy) return;
    final code = _otp.text.trim();
    if (!RegExp(r'^\d{6,8}$').hasMatch(code)) {
      _message('Enter the 6–8 digit code from your email.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _otpError = null;
    });
    try {
      final client = Supabase.instance.client;
      await client.auth.verifyOTP(
        email: _pendingEmail,
        token: code,
        type: OtpType.email,
      );
      if (!mounted) return;
      if (_otpIsPasswordReset) {
        setState(() {
          _cancelResendCooldown();
          _otpPending = false;
          _setNewPasswordPending = true;
          _password.clear();
          _confirmPassword.clear();
          _otp.clear();
        });
        _message('Code verified. Choose a new password.');
        return;
      }
      if (_otpIsSignup) {
        // The email OTP establishes a real Supabase session. Set the password
        // supplied during registration through Auth, then return to sign-in.
        try {
          await client.auth.updateUser(
            UserAttributes(password: _password.text),
          );
          try {
            await _recordUsedPassword(_password.text);
          } catch (_) {
            // Do not interrupt a completed signup if local history is unavailable.
          }
        } on AuthException catch (error) {
          if (error.message.toLowerCase().contains(
            'new password should be different from the old password',
          )) {
            // An existing account was verified through the signup OTP route.
            // Do not leave the user on OTP or expose the Auth error wording.
            await client.auth.signOut();
            if (!mounted) return;
            await _rememberRegisteredEmail(_pendingEmail);
            _switchToSignIn();
            _message('This email is already registered. Please sign in.');
            return;
          }
          rethrow;
        }
        if (!mounted) return;
        await _tryBootstrapFirstAdmin(client);
        if (!mounted) return;
        await _rememberRegisteredEmail(_pendingEmail);
        await client.auth.signOut();
        if (!mounted) return;
        setState(() {
          _cancelResendCooldown();
          _otpPending = false;
          _creatingAccount = false;
          _password.clear();
          _confirmPassword.clear();
          _otp.clear();
        });
        _message('Email verified. You can now sign in with your password.');
        return;
      }

      await _tryBootstrapFirstAdmin(client);
      if (!mounted) return;
      final role = await client.rpc('current_staff_role');
      if (!mounted) return;
      if (role != 'admin' && role != 'cashier') {
        await client.auth.signOut();
        _message(
          'This account has not been assigned an Admin or Cashier role.',
        );
        return;
      }
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const PosPage()),
      );
    } on AuthException catch (e) {
      if (mounted) {
        setState(() {
          final message = e.message.toLowerCase();
          _otpError =
              message.contains('token has expired') ||
                  message.contains('invalid token')
              ? 'That code was not accepted. If you requested another code, enter the newest code from your email. The countdown is only the resend wait.'
              : _friendlyAuthError(
                  e,
                  registrationAttempt: _otpIsSignup,
                  otpLoginAttempt: !_otpIsSignup && !_otpIsPasswordReset,
                );
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _otpError =
              'That code was not accepted. Use the newest code from your email. The countdown below is only the wait before you can request another code.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resendOtp() async {
    if (_busy || _cooldownRemaining > 0) return;
    setState(() {
      _busy = true;
      _otpError = null;
    });
    try {
      final client = Supabase.instance.client;
      await client.auth.signInWithOtp(
        email: _pendingEmail,
        shouldCreateUser: _otpIsSignup && !_otpIsPasswordReset,
        data: _otpIsSignup && _displayName.text.trim().isNotEmpty
            ? {'display_name': _displayName.text.trim()}
            : null,
      );
      if (!mounted) return;
      setState(() => _otpError = null);
      _startResendCooldown();
      _message(
        _otpIsPasswordReset
            ? 'A new password reset code was sent to $_pendingEmail.'
            : 'A new code was sent to $_pendingEmail.',
      );
    } on AuthException catch (e) {
      _message(
        _friendlyAuthError(
          e,
          registrationAttempt: _otpIsSignup,
          otpLoginAttempt: !_otpIsSignup && !_otpIsPasswordReset,
        ),
      );
    } catch (_) {
      _message('Could not resend code. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    if (_busy || _resetCooldownRemaining > 0) return;
    if (!_email.text.trim().contains('@')) {
      _message('Enter your email address first.');
      return;
    }
    setState(() => _busy = true);
    try {
      final email = _email.text.trim();
      await Supabase.instance.client.auth.signInWithOtp(
        email: email,
        shouldCreateUser: false,
      );
      _startResetCooldown();
      if (!mounted) return;
      setState(() {
        _creatingAccount = false;
        _passwordLogin = true;
        _otpPending = true;
        _otpIsSignup = false;
        _otpIsPasswordReset = true;
        _pendingEmail = email;
        _otp.clear();
      });
      _startResendCooldown();
      _message('A password reset code was sent to $email.');
    } on AuthException catch (e) {
      final message = e.message.toLowerCase();
      final waitMatch = RegExp(r'after (\d+) seconds?').firstMatch(message);
      if (message.contains('only request this after') ||
          message.contains('rate limit')) {
        _startResetCooldown(
          waitMatch == null ? 6 : int.parse(waitMatch.group(1)!),
        );
        _message('Please wait before requesting another reset code.');
      } else {
        _message(e.message);
      }
    } catch (_) {
      _message('Could not send the reset code. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startResetCooldown([int seconds = 6]) {
    _resetCooldownTimer?.cancel();
    _resetCooldownDeadline = DateTime.now().add(Duration(seconds: seconds));
    setState(() => _resetCooldownSeconds = seconds);
    _resetCooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final remaining = _resetCooldownDeadline!
          .difference(DateTime.now())
          .inSeconds
          .clamp(0, seconds)
          .toInt();
      setState(() => _resetCooldownSeconds = remaining);
      if (remaining == 0) {
        timer.cancel();
        _resetCooldownTimer = null;
        _resetCooldownDeadline = null;
      }
    });
  }

  int get _resetCooldownRemaining => _resetCooldownDeadline == null
      ? 0
      : _resetCooldownDeadline!
            .difference(DateTime.now())
            .inSeconds
            .clamp(0, _resetCooldownSeconds)
            .toInt();

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Scaffold(
      backgroundColor: _cream,
      // On smaller tablets the keyboard can leave less height than the sign-in
      // card needs.  Let the page resize and scroll instead of overflowing.
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: keyboardOpen
            ? LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight - 36),
                    child: Center(child: _login(compact: true)),
                  ),
                ),
              )
            : LayoutBuilder(
                builder: (context, box) {
                  final wide = box.maxWidth >= 900;
                  return Column(
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: wide ? 44 : 24,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            const RestaurantLogo(size: 60),
                            const SizedBox(width: 13),
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'THAL ARANA',
                                  style: TextStyle(
                                    color: _ink,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 2,
                                  ),
                                ),
                                Text(
                                  'RESTAURANT',
                                  style: TextStyle(
                                    color: Color(0xFF7D857E),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 2,
                                  ),
                                ),
                              ],
                            ),
                            const Spacer(),
                            if (box.maxWidth > 450)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 15,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(30),
                                  border: Border.all(
                                    color: const Color(0xFFE7E9E1),
                                  ),
                                ),
                                child: const Row(
                                  children: [
                                    Icon(
                                      Icons.lock_outline_rounded,
                                      size: 14,
                                      color: _ink,
                                    ),
                                    SizedBox(width: 7),
                                    Text(
                                      'Staff workspace',
                                      style: TextStyle(
                                        color: _ink,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, contentBox) {
                            final compact = contentBox.maxHeight < 760;
                            return Padding(
                              padding: EdgeInsets.fromLTRB(
                                wide ? 60 : 24,
                                compact ? 4 : 16,
                                wide ? 60 : 24,
                                compact ? 4 : 16,
                              ),
                              child: wide
                                  ? Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Expanded(
                                          child: _welcome(compact: compact),
                                        ),
                                        SizedBox(width: compact ? 32 : 64),
                                        Expanded(
                                          child: Center(
                                            child: _login(compact: compact),
                                          ),
                                        ),
                                      ],
                                    )
                                  : Center(child: _login(compact: compact)),
                            );
                          },
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.only(bottom: 18),
                        child: Text(
                          'Thal Arana POS  •  Made for a great service',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF68756D),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }

  Widget _welcome({required bool compact}) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 600),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: const Color(0xFFE9EDE1),
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Text(
            'YOUR DAILY SERVICE, SIMPLIFIED',
            style: TextStyle(
              color: Color(0xFF637252),
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4,
            ),
          ),
        ),
        SizedBox(height: compact ? 12 : 20),
        Text(
          'A fresh start.\nA better service.',
          style: TextStyle(
            color: _ink,
            fontSize: compact ? 40 : 48,
            height: 1.12,
            fontWeight: FontWeight.w800,
            letterSpacing: -2,
          ),
        ),
        SizedBox(height: compact ? 10 : 17),
        const Text(
          'From the first order to the last bill,\nkeep your counter running beautifully.',
          style: TextStyle(color: Color(0xFF68756D), fontSize: 16, height: 1.7),
        ),
        SizedBox(height: compact ? 4 : 12),
        SizedBox(
          height: compact ? 190 : 260,
          width: double.infinity,
          child: CustomPaint(painter: _MealPainter()),
        ),
        const Row(
          children: [
            _Benefit(Icons.touch_app_outlined, 'Quick orders'),
            SizedBox(width: 24),
            _Benefit(Icons.receipt_long_outlined, 'Easy billing'),
            SizedBox(width: 24),
            _Benefit(Icons.favorite_border, 'Happy customers'),
          ],
        ),
      ],
    ),
  );

  Widget _login({required bool compact}) => Transform.translate(
    offset: Offset(0, compact ? -8 : 0),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 18 : 36,
          vertical: compact ? 8 : 36,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: const Color(0xFFECEEE6)),
          boxShadow: [
            BoxShadow(
              color: _ink.withValues(alpha: .045),
              blurRadius: 40,
              offset: const Offset(0, 16),
            ),
          ],
        ),
        child: AutofillGroup(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: EdgeInsets.all(compact ? 8 : 13),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF0E6),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      Icons.waving_hand_outlined,
                      color: _orange,
                      size: compact ? 20 : 26,
                    ),
                  ),
                ),
                SizedBox(height: compact ? 8 : 24),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeOutCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, .08),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: Text(
                    _setNewPasswordPending
                        ? 'Set new password'
                        : _otpPending
                        ? (_otpIsPasswordReset
                              ? 'Reset your password'
                              : _otpIsSignup
                              ? 'Verify your email'
                              : 'Check your email')
                        : _creatingAccount
                        ? 'Create your account'
                        : 'Welcome back!',
                    key: ValueKey((
                      _setNewPasswordPending,
                      _otpPending,
                      _otpIsSignup,
                      _creatingAccount,
                    )),
                    style: TextStyle(
                      color: _ink,
                      fontWeight: FontWeight.w800,
                      fontSize: compact ? 26 : 30,
                      letterSpacing: -.8,
                    ),
                  ),
                ),
                SizedBox(height: compact ? 4 : 9),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeOutCubic,
                  child: Text(
                    _setNewPasswordPending
                        ? 'Choose a new password for your account.'
                        : _otpPending
                        ? (_otpIsPasswordReset
                              ? 'Enter the 6–8 digit reset code sent to your email.'
                              : 'Enter the 6–8 digit code we sent you.')
                        : _creatingAccount
                        ? 'Get started with Thal Arana POS.'
                        : 'Sign in to start your shift.',
                    key: ValueKey((
                      _setNewPasswordPending,
                      _otpPending,
                      _otpIsSignup,
                      _creatingAccount,
                    )),
                    style: const TextStyle(
                      color: Color(0xFF68756D),
                      fontSize: 14,
                    ),
                  ),
                ),
                SizedBox(height: compact ? 8 : 30),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        opacity: _showRegisteredSignupNotice ? .32 : 1,
                        child: AbsorbPointer(
                          absorbing: _showRegisteredSignupNotice,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_setNewPasswordPending) ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 9,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _cream,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.lock_reset_rounded,
                                        size: 18,
                                        color: _orange,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          Supabase
                                                  .instance
                                                  .client
                                                  .auth
                                                  .currentUser
                                                  ?.email ??
                                              _email.text.trim(),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: _ink,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(height: compact ? 12 : 18),
                                _label('New password', compact: compact),
                                TextFormField(
                                  controller: _password,
                                  enabled: !_busy,
                                  style: _authFieldTextStyle,
                                  obscureText: _newPasswordHidden,
                                  autofillHints: const [
                                    AutofillHints.newPassword,
                                  ],
                                  textInputAction: TextInputAction.next,
                                  decoration:
                                      _decoration(
                                        'At least 8 characters',
                                        Icons.lock_outline_rounded,
                                        compact: compact,
                                      ).copyWith(
                                        suffixIcon: IconButton(
                                          tooltip: _newPasswordHidden
                                              ? 'Show password'
                                              : 'Hide password',
                                          onPressed: () => setState(
                                            () => _newPasswordHidden =
                                                !_newPasswordHidden,
                                          ),
                                          icon: Icon(
                                            _newPasswordHidden
                                                ? Icons.visibility_off_outlined
                                                : Icons.visibility_outlined,
                                          ),
                                        ),
                                      ),
                                  validator: (value) =>
                                      RegExp(
                                        r'^(?=.*[A-Za-z])(?=.*\d).{8,}$',
                                      ).hasMatch(value ?? '')
                                      ? null
                                      : 'Use 8+ characters with a letter and number',
                                ),
                                SizedBox(height: compact ? 8 : 16),
                                _label(
                                  'Confirm new password',
                                  compact: compact,
                                ),
                                TextFormField(
                                  controller: _confirmPassword,
                                  enabled: !_busy,
                                  style: _authFieldTextStyle,
                                  obscureText: _confirmNewPasswordHidden,
                                  autofillHints: const [
                                    AutofillHints.newPassword,
                                  ],
                                  textInputAction: TextInputAction.done,
                                  onFieldSubmitted: (_) =>
                                      _completePasswordReset(),
                                  decoration:
                                      _decoration(
                                        'Re-enter your new password',
                                        Icons.lock_outline_rounded,
                                        compact: compact,
                                      ).copyWith(
                                        suffixIcon: IconButton(
                                          tooltip: _confirmNewPasswordHidden
                                              ? 'Show password'
                                              : 'Hide password',
                                          onPressed: () => setState(
                                            () => _confirmNewPasswordHidden =
                                                !_confirmNewPasswordHidden,
                                          ),
                                          icon: Icon(
                                            _confirmNewPasswordHidden
                                                ? Icons.visibility_off_outlined
                                                : Icons.visibility_outlined,
                                          ),
                                        ),
                                      ),
                                  validator: (value) => value != _password.text
                                      ? 'Passwords do not match'
                                      : null,
                                ),
                                SizedBox(height: compact ? 14 : 20),
                                SizedBox(
                                  height: compact ? 48 : 54,
                                  child: FilledButton.icon(
                                    onPressed: _busy
                                        ? null
                                        : _completePasswordReset,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: _orange,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(13),
                                      ),
                                    ),
                                    icon: _busy
                                        ? const SizedBox.square(
                                            dimension: 20,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : const Icon(Icons.lock_reset_rounded),
                                    label: const Text(
                                      'Save new password',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ] else if (_otpPending) ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _cream,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.mark_email_read_outlined,
                                        size: 18,
                                        color: _orange,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _pendingEmail,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: _ink,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(height: compact ? 12 : 18),
                                _label(
                                  _otpIsPasswordReset
                                      ? '6–8 digit reset code'
                                      : '6–8 digit OTP code',
                                  compact: compact,
                                ),
                                TextFormField(
                                  controller: _otp,
                                  enabled: !_busy,
                                  onChanged: (_) {
                                    if (_otpError != null) {
                                      setState(() => _otpError = null);
                                    }
                                  },
                                  autofocus: true,
                                  keyboardType: TextInputType.number,
                                  maxLength: 8,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 1,
                                    color: _ink,
                                  ),
                                  textInputAction: TextInputAction.done,
                                  onFieldSubmitted: (_) => _verifyOtp(),
                                  decoration: _decoration(
                                    'Enter code',
                                    Icons.pin_outlined,
                                    compact: compact,
                                  ).copyWith(counterText: ''),
                                ),
                                if (_otpError != null) ...[
                                  const SizedBox(height: 6),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      _otpError!,
                                      style: const TextStyle(
                                        color: Color(0xFF9B351B),
                                        fontSize: 12,
                                        height: 1.3,
                                      ),
                                    ),
                                  ),
                                ],
                                SizedBox(height: compact ? 12 : 16),
                                SizedBox(
                                  height: compact ? 48 : 54,
                                  child: FilledButton(
                                    onPressed: _busy ? null : _verifyOtp,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: _orange,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(13),
                                      ),
                                    ),
                                    child: _busy
                                        ? const SizedBox.square(
                                            dimension: 22,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : Text(
                                            _otpIsSignup
                                                ? 'Verify email'
                                                : _otpIsPasswordReset
                                                ? 'Verify reset code'
                                                : 'Verify & sign in',
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: TextButton(
                                          onPressed: _busy
                                              ? null
                                              : () => setState(() {
                                                  _cancelResendCooldown();
                                                  _otpPending = false;
                                                  _otpIsPasswordReset = false;
                                                  _otpError = null;
                                                  _otp.clear();
                                                }),
                                          style: TextButton.styleFrom(
                                            foregroundColor: _ink,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 10,
                                            ),
                                          ),
                                          child: Text(
                                            _otpIsPasswordReset
                                                ? 'Back to sign in'
                                                : 'Change email',
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 20),
                                    Expanded(
                                      child: Align(
                                        alignment: Alignment.centerRight,
                                        child: TextButton(
                                          onPressed:
                                              (_busy || _cooldownRemaining > 0)
                                              ? null
                                              : _resendOtp,
                                          style: TextButton.styleFrom(
                                            foregroundColor: _orange,
                                            disabledForegroundColor:
                                                const Color(0xFF69756E),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 10,
                                            ),
                                          ),
                                          child: SizedBox(
                                            width: 122,
                                            child: AnimatedSwitcher(
                                              duration: const Duration(
                                                milliseconds: 180,
                                              ),
                                              switchInCurve:
                                                  Curves.easeOutCubic,
                                              switchOutCurve:
                                                  Curves.easeOutCubic,
                                              child: Text(
                                                _cooldownRemaining > 0
                                                    ? 'Resend in ${_formatCountdown(_resendSeconds)}'
                                                    : 'Resend code',
                                                key: ValueKey(
                                                  _resendSeconds > 0,
                                                ),
                                                textAlign: TextAlign.right,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.fade,
                                                softWrap: false,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ] else ...[
                                if (_creatingAccount) ...[
                                  _label(
                                    'Staff name (optional)',
                                    compact: compact,
                                  ),
                                  TextFormField(
                                    controller: _displayName,
                                    enabled: !_busy,
                                    style: _authFieldTextStyle,
                                    textInputAction: TextInputAction.next,
                                    decoration: _decoration(
                                      'Name shown on cashier reports',
                                      Icons.person_outline_rounded,
                                      compact: compact,
                                    ),
                                    validator: (value) =>
                                        (value?.trim().length ?? 0) > 80
                                        ? 'Use 80 characters or fewer'
                                        : null,
                                  ),
                                  SizedBox(height: compact ? 6 : 16),
                                ],
                                _label('Email address', compact: compact),
                                TextFormField(
                                  controller: _email,
                                  enabled: !_busy,
                                  style: _authFieldTextStyle,
                                  keyboardType: TextInputType.emailAddress,
                                  textInputAction:
                                      _creatingAccount || _passwordLogin
                                      ? TextInputAction.next
                                      : TextInputAction.done,
                                  onFieldSubmitted: (_) {
                                    if (!_creatingAccount && !_passwordLogin) {
                                      _signIn();
                                    }
                                  },
                                  autofillHints: const [AutofillHints.username],
                                  decoration: _decoration(
                                    'Enter your email',
                                    Icons.mail_outline_rounded,
                                    compact: compact,
                                  ),
                                  validator: (v) =>
                                      RegExp(
                                        r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                                      ).hasMatch(v?.trim() ?? '')
                                      ? null
                                      : 'Enter a valid email address',
                                ),
                                if (_creatingAccount || _passwordLogin) ...[
                                  SizedBox(height: compact ? 6 : 16),
                                  _label('Password', compact: compact),
                                  TextFormField(
                                    controller: _password,
                                    enabled: !_busy,
                                    style: _authFieldTextStyle,
                                    obscureText: _hidden,
                                    autofillHints: [
                                      _creatingAccount
                                          ? AutofillHints.newPassword
                                          : AutofillHints.password,
                                    ],
                                    textInputAction: _creatingAccount
                                        ? TextInputAction.next
                                        : TextInputAction.done,
                                    onFieldSubmitted: (_) {
                                      if (!_creatingAccount) _signIn();
                                    },
                                    decoration:
                                        _decoration(
                                          'Enter your password',
                                          Icons.lock_outline_rounded,
                                          compact: compact,
                                        ).copyWith(
                                          suffixIcon: Semantics(
                                            button: true,
                                            label: _hidden
                                                ? 'Show password'
                                                : 'Hide password',
                                            child: IconButton(
                                              tooltip: null,
                                              padding: EdgeInsets.zero,
                                              constraints:
                                                  const BoxConstraints.tightFor(
                                                    width: 40,
                                                    height: 40,
                                                  ),
                                              style: ButtonStyle(
                                                overlayColor:
                                                    const WidgetStatePropertyAll<
                                                      Color?
                                                    >(Colors.transparent),
                                                splashFactory:
                                                    NoSplash.splashFactory,
                                              ),
                                              onPressed: () => setState(
                                                () => _hidden = !_hidden,
                                              ),
                                              icon: AnimatedSwitcher(
                                                duration: const Duration(
                                                  milliseconds: 220,
                                                ),
                                                switchInCurve:
                                                    Curves.easeOutCubic,
                                                switchOutCurve:
                                                    Curves.easeOutCubic,
                                                transitionBuilder:
                                                    (
                                                      child,
                                                      animation,
                                                    ) => FadeTransition(
                                                      opacity: animation,
                                                      child: ScaleTransition(
                                                        scale: Tween<double>(
                                                          begin: .82,
                                                          end: 1,
                                                        ).animate(animation),
                                                        child: child,
                                                      ),
                                                    ),
                                                child: Icon(
                                                  _hidden
                                                      ? Icons
                                                            .visibility_off_outlined
                                                      : Icons
                                                            .visibility_outlined,
                                                  key: ValueKey(_hidden),
                                                  size: 20,
                                                  color: const Color(
                                                    0xFF68756D,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    validator: (v) {
                                      if (v?.isEmpty ?? true) {
                                        return 'Enter your password';
                                      }
                                      if (_creatingAccount && v!.length < 8) {
                                        return 'Use at least 8 characters';
                                      }
                                      return null;
                                    },
                                  ),
                                ],
                                if (_creatingAccount) ...[
                                  SizedBox(height: compact ? 6 : 16),
                                  _label('Confirm password', compact: compact),
                                  TextFormField(
                                    controller: _confirmPassword,
                                    enabled: !_busy,
                                    style: _authFieldTextStyle,
                                    obscureText: _hidden,
                                    textInputAction: TextInputAction.done,
                                    onFieldSubmitted: (_) => _signIn(),
                                    decoration: _decoration(
                                      'Re-enter your password',
                                      Icons.lock_outline_rounded,
                                      compact: compact,
                                    ),
                                    validator: (v) => v != _password.text
                                        ? 'Passwords do not match'
                                        : null,
                                  ),
                                ],
                                if (!_creatingAccount &&
                                    !_setNewPasswordPending)
                                  Row(
                                    children: [
                                      if (_passwordLogin)
                                        TextButton(
                                          onPressed:
                                              (_busy ||
                                                  _resetCooldownRemaining > 0)
                                              ? null
                                              : _reset,
                                          style: TextButton.styleFrom(
                                            foregroundColor: _orange,
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 8,
                                            ),
                                          ),
                                          child: Text(
                                            _resetCooldownSeconds > 0
                                                ? 'Try again in ${_resetCooldownSeconds}s'
                                                : 'Forgot password?',
                                            style: const TextStyle(
                                              fontSize: 12,
                                            ),
                                          ),
                                        )
                                      else
                                        const Spacer(),
                                      const Spacer(),
                                      TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => setState(() {
                                                _passwordLogin =
                                                    !_passwordLogin;
                                                _password.clear();
                                              }),
                                        style: TextButton.styleFrom(
                                          foregroundColor: _orange,
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 8,
                                          ),
                                        ),
                                        child: Text(
                                          _passwordLogin
                                              ? 'Use email code instead'
                                              : 'Use password instead',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    ],
                                  ),
                                SizedBox(height: compact ? 14 : 20),
                                SizedBox(
                                  height: compact ? 48 : 54,
                                  child: FilledButton(
                                    onPressed: _busy
                                        ? null
                                        : _setNewPasswordPending
                                        ? _completePasswordReset
                                        : _signIn,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: _orange,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(13),
                                      ),
                                    ),
                                    child: _busy
                                        ? const SizedBox.square(
                                            dimension: 22,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Text(
                                                _setNewPasswordPending
                                                    ? 'Save new password'
                                                    : _creatingAccount
                                                    ? 'Create account'
                                                    : _passwordLogin
                                                    ? 'Sign in to POS'
                                                    : 'Send login OTP',
                                                style: const TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              const Icon(
                                                Icons.arrow_forward_rounded,
                                                size: 19,
                                              ),
                                            ],
                                          ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (_showRegisteredSignupNotice)
                        Positioned.fill(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
                              child: Container(
                                alignment: Alignment.center,
                                padding: const EdgeInsets.all(18),
                                color: Colors.white.withValues(alpha: .72),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.mark_email_read_outlined,
                                      color: _orange,
                                      size: 30,
                                    ),
                                    const SizedBox(height: 10),
                                    const Text(
                                      'Account already registered',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: _ink,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    const Text(
                                      'Please sign in with this email to continue.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Color(0xFF68756D),
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    TextButton.icon(
                                      onPressed: _busy ? null : _switchToSignIn,
                                      icon: const Icon(Icons.login_rounded),
                                      label: const Text('Go to sign in'),
                                      style: TextButton.styleFrom(
                                        foregroundColor: _orange,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(height: compact ? 6 : 14),
                if (!(_otpPending && _otpIsPasswordReset))
                  TextButton(
                    onPressed: _busy
                        ? null
                        : _setNewPasswordPending
                        ? _cancelPasswordReset
                        : () {
                            _form.currentState?.reset();
                            setState(() {
                              _creatingAccount = !_creatingAccount;
                              _passwordLogin = true;
                              _password.clear();
                              _confirmPassword.clear();
                            });
                          },
                    style: TextButton.styleFrom(foregroundColor: _ink),
                    child: Text(
                      _setNewPasswordPending
                          ? 'Back to sign in'
                          : _creatingAccount
                          ? 'Already have an account? Sign in'
                          : 'New here? Create an account',
                    ),
                  ),
                if (!compact) ...[
                  const SizedBox(height: 26),
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        color: Color(0xFF68756D),
                        size: 14,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Secure access for your restaurant team',
                        style: TextStyle(
                          color: Color(0xFF68756D),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _label(String text, {required bool compact}) => Padding(
    padding: EdgeInsets.only(bottom: compact ? 2 : 9),
    child: Text(
      text,
      style: TextStyle(
        color: _ink,
        fontSize: compact ? 11 : 12,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
  InputDecoration _decoration(
    String hint,
    IconData icon, {
    required bool compact,
  }) => InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: Color(0xFF68756D), fontSize: 13),
    errorMaxLines: compact ? 1 : null,
    errorStyle: compact ? const TextStyle(fontSize: 11, height: 1) : null,
    prefixIcon: Icon(icon, size: 20, color: const Color(0xFF748177)),
    filled: true,
    fillColor: const Color(0xFFFAFBF7),
    contentPadding: EdgeInsets.symmetric(
      horizontal: 16,
      vertical: compact ? 12 : 19,
    ),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFE5E9DF)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFE5E9DF)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: _orange, width: 1.5),
    ),
  );
}

class _Benefit extends StatelessWidget {
  const _Benefit(this.icon, this.text);
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Icon(icon, color: const Color(0xFF79846B), size: 21),
      const SizedBox(height: 7),
      Text(
        text,
        style: const TextStyle(color: Color(0xFF68756D), fontSize: 10),
      ),
    ],
  );
}

/// Resolution independent food illustration for the tablet welcome panel.
class _MealPainter extends CustomPainter {
  const _MealPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2 + 12);
    final scale = (size.width / 460).clamp(.4, 1.15);
    canvas.scale(scale);
    final paint = Paint();
    void oval(Rect rect, Color color) =>
        canvas.drawOval(rect, paint..color = color);
    oval(const Rect.fromLTWH(-185, 74, 370, 36), const Color(0xFFE7E8DC));
    oval(const Rect.fromLTWH(-158, -86, 316, 188), const Color(0xFFE2E7D5));
    oval(const Rect.fromLTWH(-151, -95, 302, 182), const Color(0xFFFFFFFF));
    oval(const Rect.fromLTWH(-128, -78, 256, 146), const Color(0xFFF0F0E6));
    oval(const Rect.fromLTWH(-112, -65, 225, 124), const Color(0xFFDFC47F));
    for (var i = 0; i < 90; i++) {
      final x = ((i * 47) % 204 - 102).toDouble();
      final y = ((i * 31) % 86 - 48).toDouble();
      if ((x * x / 11000 + y * y / 2600) < 1) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, 9, 3),
            const Radius.circular(2),
          ),
          paint
            ..color = i % 4 == 0
                ? const Color(0xFFC5904A)
                : const Color(0xFFF5DFAC),
        );
      }
    }
    oval(const Rect.fromLTWH(10, -60, 85, 64), const Color(0xFFFDFBF0));
    oval(const Rect.fromLTWH(35, -45, 35, 29), const Color(0xFFF4B836));
    for (var i = 0; i < 7; i++) {
      oval(
        Rect.fromLTWH(-115 + i * 7, 5 + (i % 2) * 9, 35, 21),
        i.isEven ? const Color(0xFF638459) : const Color(0xFF87A266),
      );
    }
    oval(const Rect.fromLTWH(65, 12, 30, 26), const Color(0xFFCF6849));
    oval(const Rect.fromLTWH(77, 27, 30, 23), const Color(0xFFE38A64));
    canvas.drawLine(
      const Offset(-176, -63),
      const Offset(-203, 77),
      paint
        ..color = const Color(0xFF8B9B83)
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round,
    );
    for (var i = 0; i < 3; i++) {
      canvas.drawLine(
        Offset(-181 + i * 6, -87),
        Offset(-185 + i * 6, -58),
        paint..strokeWidth = 3,
      );
    }
    canvas.drawLine(
      const Offset(171, -38),
      const Offset(193, 77),
      paint..strokeWidth = 7,
    );
    oval(const Rect.fromLTWH(154, -83, 26, 52), const Color(0xFF8B9B83));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
