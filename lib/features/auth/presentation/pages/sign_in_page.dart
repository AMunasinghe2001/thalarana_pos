import 'package:flutter/material.dart';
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
  bool _creatingAccount = false;
  bool _hidden = true;
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _displayName.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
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
      if (_creatingAccount) {
        final result = await Supabase.instance.client.auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          data: _displayName.text.trim().isEmpty
              ? null
              : {'display_name': _displayName.text.trim()},
        );
        if (!mounted) return;
        // Confirmation-disabled projects may immediately create a session.
        // End it so registration consistently returns to the sign-in form.
        if (result.session != null) {
          await Supabase.instance.client.auth.signOut();
          if (!mounted) return;
        }
        setState(() {
          _creatingAccount = false;
          _password.clear();
          _confirmPassword.clear();
          _form.currentState?.reset();
        });
        _message(
          result.session == null
              ? 'Check your email to confirm your account, then sign in. If already registered, use Sign in.'
              : 'Account created. You can now sign in.',
        );
        return;
      }
      final client = Supabase.instance.client;
      await client.auth.signInWithPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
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
      _message(e.message);
    } catch (_) {
      _message('Unable to continue. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    if (!_email.text.trim().contains('@')) {
      _message('Enter your email address first.');
      return;
    }
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(
        _email.text.trim(),
      );
      _message('Check your inbox for the password reset email.');
    } on AuthException catch (e) {
      _message(e.message);
    } catch (_) {
      _message('Could not send the email. Please try again.');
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
                  vertical: 22,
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
                          'RICE & KOTHTHU',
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
                child: SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: (box.maxHeight - 130).clamp(
                        0,
                        double.infinity,
                      ),
                    ),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        wide ? 60 : 24,
                        16,
                        wide ? 60 : 24,
                        28,
                      ),
                      child: wide
                          ? Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Expanded(child: _welcome()),
                                const SizedBox(width: 64),
                                Expanded(child: Center(child: _login())),
                              ],
                            )
                          : Center(child: _login()),
                    ),
                  ),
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

  Widget _welcome() => ConstrainedBox(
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
        const SizedBox(height: 20),
        const Text(
          'A fresh start.\nA better service.',
          style: TextStyle(
            color: _ink,
            fontSize: 48,
            height: 1.12,
            fontWeight: FontWeight.w800,
            letterSpacing: -2,
          ),
        ),
        const SizedBox(height: 17),
        const Text(
          'From the first order to the last bill,\nkeep your counter running beautifully.',
          style: TextStyle(color: Color(0xFF7E877F), fontSize: 16, height: 1.7),
        ),
        const SizedBox(height: 12),
        const SizedBox(
          height: 260,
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

  Widget _login() => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 460),
    child: Container(
      padding: const EdgeInsets.all(36),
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
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF0E6),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(
                    Icons.waving_hand_outlined,
                    color: _orange,
                    size: 26,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                _creatingAccount ? 'Create your account' : 'Welcome back!',
                style: const TextStyle(
                  color: _ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 30,
                  letterSpacing: -.8,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                _creatingAccount
                    ? 'Get started with Thalarana POS.'
                    : 'Sign in to start your shift.',
                style: const TextStyle(color: Color(0xFF8B928C), fontSize: 14),
              ),
              const SizedBox(height: 30),
              if (_creatingAccount) ...[
                _label('Staff name (optional)'),
                TextFormField(
                  controller: _displayName,
                  enabled: !_busy,
                  textInputAction: TextInputAction.next,
                  decoration: _decoration(
                    'Name shown on cashier reports',
                    Icons.person_outline_rounded,
                  ),
                  validator: (value) => (value?.trim().length ?? 0) > 80
                      ? 'Use 80 characters or fewer'
                      : null,
                ),
                const SizedBox(height: 20),
              ],
              _label('Email address'),
              TextFormField(
                controller: _email,
                enabled: !_busy,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.username],
                decoration: _decoration(
                  'Enter your email',
                  Icons.mail_outline_rounded,
                ),
                validator: (v) =>
                    RegExp(
                      r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                    ).hasMatch(v?.trim() ?? '')
                    ? null
                    : 'Enter a valid email address',
              ),
              const SizedBox(height: 20),
              _label('Password'),
              TextFormField(
                controller: _password,
                enabled: !_busy,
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
                    ).copyWith(
                      suffixIcon: IconButton(
                        tooltip: _hidden ? 'Show password' : 'Hide password',
                        onPressed: () => setState(() => _hidden = !_hidden),
                        icon: Icon(
                          _hidden
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 20,
                          color: const Color(0xFF9DA49D),
                        ),
                      ),
                    ),
                validator: (v) {
                  if (v?.isEmpty ?? true) return 'Enter your password';
                  if (_creatingAccount && v!.length < 8) {
                    return 'Use at least 8 characters';
                  }
                  return null;
                },
              ),
              if (_creatingAccount) ...[
                const SizedBox(height: 20),
                _label('Confirm password'),
                TextFormField(
                  controller: _confirmPassword,
                  enabled: !_busy,
                  obscureText: _hidden,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _signIn(),
                  decoration: _decoration(
                    'Re-enter your password',
                    Icons.lock_outline_rounded,
                  ),
                  validator: (v) =>
                      v != _password.text ? 'Passwords do not match' : null,
                ),
              ],
              if (!_creatingAccount)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _busy ? null : _reset,
                    style: TextButton.styleFrom(foregroundColor: _orange),
                    child: const Text(
                      'Forgot password?',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              SizedBox(
                height: 56,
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
                                  : 'Sign in to POS',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Icon(Icons.arrow_forward_rounded, size: 19),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: 14),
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
                    style: TextStyle(color: Color(0xFF9AA196), fontSize: 10),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Text(
      text,
      style: const TextStyle(
        color: _ink,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
  InputDecoration _decoration(String hint, IconData icon) => InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: Color(0xFFADB3AA), fontSize: 13),
    prefixIcon: Icon(icon, size: 20, color: const Color(0xFF9BA597)),
    filled: true,
    fillColor: const Color(0xFFFAFBF7),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 19),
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
