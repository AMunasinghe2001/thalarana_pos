import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/supabase_config.dart';
import 'core/theme/app_theme.dart';
import 'features/pos/presentation/pages/pos_page.dart';
import 'features/auth/presentation/pages/sign_in_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: SupabaseConfig.url,
    publishableKey: SupabaseConfig.publishableKey,
  );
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
