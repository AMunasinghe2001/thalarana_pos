import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/theme/app_theme.dart';
import 'features/pos/presentation/pages/pos_page.dart';
import 'features/auth/presentation/pages/sign_in_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env');
  final url = dotenv.env['SUPABASE_URL']?.trim();
  final key = dotenv.env['SUPABASE_ANON_KEY']?.trim();
  if (url == null ||
      url.isEmpty ||
      key == null ||
      key.isEmpty ||
      key == 'your_actual_supabase_anon_key_here') {
    throw StateError(
      'Set SUPABASE_URL and a valid public SUPABASE_ANON_KEY in .env before starting the app.',
    );
  }
  await Supabase.initialize(url: url, publishableKey: key);
  runApp(const ThalaranaPosApp());
}

class ThalaranaPosApp extends StatelessWidget {
  const ThalaranaPosApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Thalarana POS',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    home: Supabase.instance.client.auth.currentSession == null
        ? const SignInPage()
        : const PosPage(),
  );
}
