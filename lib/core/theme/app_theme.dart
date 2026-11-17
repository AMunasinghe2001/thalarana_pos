import 'package:flutter/material.dart';

abstract final class AppTheme {
  static const posGreen = Color(0xFF26C778);
  static const posPanel = Color(0xFF202623);
  static ThemeData get pos => ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    scaffoldBackgroundColor: const Color(0xFF131916),
    colorScheme: ColorScheme.fromSeed(
      seedColor: posGreen,
      brightness: Brightness.dark,
      primary: posGreen,
      surface: posPanel,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFF19211C),
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFF151C18),
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: posGreen,
        foregroundColor: const Color(0xFF102418),
        minimumSize: const Size(44, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: posPanel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
  );
  static ThemeData get light => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFFB74721),
      brightness: Brightness.light,
    ),
    useMaterial3: true,
  );
}
