import 'package:flutter/material.dart';

abstract final class AppTheme {
  static ThemeData get light => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFFB74721),
      brightness: Brightness.light,
    ),
    useMaterial3: true,
  );
}
