import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app_update/app_update_overlay.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/pages/sign_in_page.dart';
import 'features/pos/presentation/pages/pos_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env');
  final configuredUrl = dotenv.env['SUPABASE_URL']?.trim();
  final key = dotenv.env['SUPABASE_ANON_KEY']?.trim();
  if (configuredUrl == null ||
      configuredUrl.isEmpty ||
      key == null ||
      key.isEmpty ||
      key == 'your_actual_supabase_anon_key_here') {
    throw StateError(
      'Set SUPABASE_URL and a valid public SUPABASE_ANON_KEY in .env before starting the app.',
    );
  }
  final projectUri = Uri.tryParse(configuredUrl);
  if (projectUri == null ||
      !projectUri.hasScheme ||
      projectUri.host.isEmpty ||
      !{'https', 'http'}.contains(projectUri.scheme)) {
    throw StateError('SUPABASE_URL must be the Supabase project URL.');
  }
  final path = projectUri.path.replaceAll(RegExp(r'/+$'), '');
  if (path.isNotEmpty && path != '/rest/v1') {
    throw StateError(
      'SUPABASE_URL must be the project URL, not an API endpoint path.',
    );
  }
  final url = projectUri
      .replace(path: '', query: null, fragment: null)
      .toString();
  await Supabase.initialize(url: url, publishableKey: key);
  await AppThemeMode.load();
  runApp(const ThalaranaPosApp());
}

class ThalaranaPosApp extends StatelessWidget {
  const ThalaranaPosApp({super.key, this.home});

  final Widget? home;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
    valueListenable: AppThemeMode.selected,
    builder: (context, mode, _) => MaterialApp(
      title: 'Thal Arana POS',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.pos,
      themeMode: mode,
      // AppBar handles the status bar; protect every route and dialog against
      // tablet cutouts and the gesture/navigation bar in either orientation.
      builder: (context, child) => AppUpdateOverlay(
        child: SafeArea(top: false, child: child ?? const SizedBox.shrink()),
      ),
      home: home ?? const _StaffSessionGate(),
    ),
  );
}

class _StaffSessionGate extends StatefulWidget {
  const _StaffSessionGate();

  @override
  State<_StaffSessionGate> createState() => _StaffSessionGateState();
}

class _StaffSessionGateState extends State<_StaffSessionGate> {
  late final Future<bool> _authorized = _check();

  Future<bool> _check() async {
    final client = Supabase.instance.client;
    try {
      // Require an explicit sign-in on every app launch. Keep the remote
      // session valid elsewhere by clearing this device's persisted session.
      await client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // The sign-in screen remains available even if local cleanup fails.
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _authorized,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (snapshot.data == true) return const PosPage();
      return const SignInPage();
    },
  );
}
