import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../pos/presentation/pages/pos_page.dart';
import '../../../../core/widgets/restaurant_logo.dart';

const _ink = Color(0xFF26362E);
const _orange = Color(0xFFE87736);
const _cream = Color(0xFFF7F5EF);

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
  bool _otpPending = false;
  bool _otpIsSignup = false;
  String _pendingEmail = '';
  int _resendSeconds = 0;
  Timer? _resendTimer;
  bool _hidden = true;
  bool _busy = false;

  @override
  void dispose() {
    _resendTimer?.cancel();
    _email.dispose();
    _displayName.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _otp.dispose();
    super.dispose();
  }

  void _startResendCooldown() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = 30);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendSeconds <= 1) {
        timer.cancel();
        setState(() => _resendSeconds = 0);
      } else {
        setState(() => _resendSeconds--);
      }
    });
  }

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _signIn() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final client = Supabase.instance.client;
      final email = _email.text.trim();
      if (_creatingAccount) {
        final result = await client.auth.signUp(
          email: email,
          password: _password.text,
          data: _displayName.text.trim().isEmpty
              ? null
              : {'display_name': _displayName.text.trim()},
        );
        if (!mounted) return;
        if (result.session != null) {
          await client.auth.signOut();
          if (!mounted) return;
          setState(() {
            _creatingAccount = false;
            _password.clear();
            _confirmPassword.clear();
            _form.currentState?.reset();
          });
          _message('Account created. Sign in with your email OTP.');
          return;
        }
        setState(() {
          _otpPending = true;
          _otpIsSignup = true;
          _pendingEmail = email;
          _otp.clear();
        });
        _startResendCooldown();
        _message('Enter the 6-digit verification code sent to $email.');
        return;
      }

      await client.auth.signInWithOtp(
        email: email,
        shouldCreateUser: false,
      );
      if (!mounted) return;
      setState(() {
        _otpPending = true;
        _otpIsSignup = false;
        _pendingEmail = email;
        _otp.clear();
      });
      _startResendCooldown();
      _message('Enter the 6-digit login code sent to $email.');
    } on AuthException catch (e) {
      _message(e.message);
    } catch (_) {
      _message('Unable to continue. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyOtp() async {
    if (_busy) return;
    final code = _otp.text.trim();
    if (code.length < 6) {
      _message('Enter the 6-digit code from your email.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final client = Supabase.instance.client;
      await client.auth.verifyOTP(
        email: _pendingEmail,
        token: code,
        type: _otpIsSignup ? OtpType.signup : OtpType.email,
      );
      if (!mounted) return;
      if (_otpIsSignup) {
        await client.auth.signOut();
        if (!mounted) return;
        setState(() {
          _otpPending = false;
          _creatingAccount = false;
          _password.clear();
          _confirmPassword.clear();
          _otp.clear();
        });
        _message('Email verified! Now sign in with your email OTP.');
        return;
      }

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
      _message(e.message);
    } catch (_) {
      _message('Invalid or expired code. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resendOtp() async {
    if (_busy || _resendSeconds > 0) return;
    setState(() => _busy = true);
    try {
      final client = Supabase.instance.client;
      if (_otpIsSignup) {
        await client.auth.resend(type: OtpType.signup, email: _pendingEmail);
      } else {
        await client.auth.signInWithOtp(
          email: _pendingEmail,
          shouldCreateUser: false,
        );
      }
      if (!mounted) return;
      _startResendCooldown();
      _message('A new code was sent to $_pendingEmail.');
    } on AuthException catch (e) {
      _message(e.message);
    } catch (_) {
      _message('Could not resend code. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _cream,
    body: SafeArea(
      child: LayoutBuilder(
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
                          'THALARANA',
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
                          border: Border.all(color: const Color(0xFFE7E9E1)),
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
                              style: TextStyle(color: _ink, fontSize: 12),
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
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Expanded(child: _welcome(compact: compact)),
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
                  'Thalarana POS  •  Made for a great service',
                  style: TextStyle(fontSize: 11, color: Color(0xFF92988F)),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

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
          style: TextStyle(color: Color(0xFF7E877F), fontSize: 16, height: 1.7),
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
        padding: EdgeInsets.all(compact ? 8 : 36),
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
                Text(
                  _creatingAccount ? 'Create your account' : 'Welcome back!',
                  style: TextStyle(
                    color: _ink,
                    fontWeight: FontWeight.w800,
                    fontSize: compact ? 26 : 30,
                    letterSpacing: -.8,
                  ),
                ),
                SizedBox(height: compact ? 4 : 9),
                Text(
                  _creatingAccount
                      ? 'Get started with Thalarana POS.'
                      : 'Sign in to start your shift.',
                  style: const TextStyle(
                    color: Color(0xFF8B928C),
                    fontSize: 14,
                  ),
                ),
                SizedBox(height: compact ? 8 : 30),
                if (_otpPending) ...[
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
                  _label('6-digit OTP code', compact: compact),
                  TextFormField(
                    controller: _otp,
                    enabled: !_busy,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    textAlign: TextAlign.center,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 8,
                      color: _ink,
                    ),
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _verifyOtp(),
                    decoration: _decoration(
                      '000000',
                      Icons.pin_outlined,
                      compact: compact,
                    ).copyWith(counterText: ''),
                  ),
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
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _otpPending = false;
                                _otp.clear();
                              }),
                        style: TextButton.styleFrom(foregroundColor: _ink),
                        child: const Text('Change email'),
                      ),
                      TextButton(
                        onPressed: (_busy || _resendSeconds > 0)
                            ? null
                            : _resendOtp,
                        style: TextButton.styleFrom(foregroundColor: _orange),
                        child: Text(
                          _resendSeconds > 0
                              ? 'Resend in ${_resendSeconds}s'
                              : 'Resend code',
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  if (_creatingAccount) ...[
                    _label('Staff name (optional)', compact: compact),
                    TextFormField(
                      controller: _displayName,
                      enabled: !_busy,
                      textInputAction: TextInputAction.next,
                      decoration: _decoration(
                        'Name shown on cashier reports',
                        Icons.person_outline_rounded,
                        compact: compact,
                      ),
                      validator: (value) => (value?.trim().length ?? 0) > 80
                          ? 'Use 80 characters or fewer'
                          : null,
                    ),
                    SizedBox(height: compact ? 6 : 16),
                  ],
                  _label('Email address', compact: compact),
                  TextFormField(
                    controller: _email,
                    enabled: !_busy,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: _creatingAccount
                        ? TextInputAction.next
                        : TextInputAction.done,
                    onFieldSubmitted: (_) {
                      if (!_creatingAccount) _signIn();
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
                  if (_creatingAccount) ...[
                    SizedBox(height: compact ? 6 : 16),
                    _label('Password', compact: compact),
                    TextFormField(
                      controller: _password,
                      enabled: !_busy,
                      obscureText: _hidden,
                      autofillHints: const [AutofillHints.newPassword],
                      textInputAction: TextInputAction.next,
                      decoration:
                          _decoration(
                            'Enter your password',
                            Icons.lock_outline_rounded,
                            compact: compact,
                          ).copyWith(
                            suffixIcon: Center(
                              widthFactor: 1,
                              child: SizedBox.square(
                                dimension: 40,
                                child: IconButton(
                                  padding: EdgeInsets.zero,
                                  tooltip: _hidden
                                      ? 'Show password'
                                      : 'Hide password',
                                  onPressed: () =>
                                      setState(() => _hidden = !_hidden),
                                  icon: Icon(
                                    _hidden
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    size: 20,
                                    color: const Color(0xFF9DA49D),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      validator: (v) {
                        if (v?.isEmpty ?? true) return 'Enter your password';
                        if (v!.length < 8) {
                          return 'Use at least 8 characters';
                        }
                        return null;
                      },
                    ),
                    SizedBox(height: compact ? 6 : 16),
                    _label('Confirm password', compact: compact),
                    TextFormField(
                      controller: _confirmPassword,
                      enabled: !_busy,
                      obscureText: _hidden,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _signIn(),
                      decoration: _decoration(
                        'Re-enter your password',
                        Icons.lock_outline_rounded,
                        compact: compact,
                      ),
                      validator: (v) =>
                          v != _password.text ? 'Passwords do not match' : null,
                    ),
                  ],
                  SizedBox(height: compact ? 14 : 20),
                  SizedBox(
                    height: compact ? 48 : 54,
                    child: FilledButton(
                      onPressed: _busy ? null : _signIn,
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
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  _creatingAccount
                                      ? 'Create account'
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
                SizedBox(height: compact ? 6 : 14),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () {
                          _form.currentState?.reset();
                          setState(() {
                            _creatingAccount = !_creatingAccount;
                            _password.clear();
                            _confirmPassword.clear();
                          });
                        },
                  style: TextButton.styleFrom(foregroundColor: _ink),
                  child: Text(
                    _creatingAccount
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
                        color: Color(0xFFA0A79E),
                        size: 14,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Secure access for your restaurant team',
                        style: TextStyle(
                          color: Color(0xFF9AA196),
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
    hintStyle: const TextStyle(color: Color(0xFFADB3AA), fontSize: 13),
    errorMaxLines: compact ? 1 : null,
    errorStyle: compact ? const TextStyle(fontSize: 11, height: 1) : null,
    prefixIcon: Icon(icon, size: 20, color: const Color(0xFF9BA597)),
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
        style: const TextStyle(color: Color(0xFF87907F), fontSize: 10),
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
