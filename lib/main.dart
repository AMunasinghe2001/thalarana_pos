import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/theme/app_theme.dart';
import 'features/pos/presentation/pages/pos_page.dart';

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
      title: 'Thalarana POS',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.pos,
      themeMode: mode,
      // AppBar handles the status bar; protect every route and dialog against
      // tablet cutouts and the gesture/navigation bar in either orientation.
      builder: (context, child) =>
          SafeArea(top: false, child: child ?? const SizedBox.shrink()),
      // Temporarily open the POS directly while developing the app.
      home: home ?? const PosPage(),
    ),
  );
}
