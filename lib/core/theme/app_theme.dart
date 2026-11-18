import 'package:flutter/material.dart';

abstract final class AppTheme {
  static const posGreen = Color(0xFF26C778);
  static const posPanel = Color(0xFF202623);

  /// Shared calendar palette. Individual controls retain shaped hover,
  /// pressed and keyboard feedback, including the custom month/year button.
  static Widget datePickerBuilder(BuildContext context, Widget? child) => Theme(
    data: pos.copyWith(
      datePickerTheme: DatePickerThemeData(
        backgroundColor: posPanel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        headerBackgroundColor: const Color(0xFF19211C),
        headerForegroundColor: const Color(0xFFE5ECE6),
        subHeaderForegroundColor: posGreen,
        toggleButtonTextStyle: const TextStyle(
          color: posGreen,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        dayOverlayColor: WidgetStateProperty.resolveWith(_calendarOverlay),
        yearOverlayColor: WidgetStateProperty.resolveWith(_calendarOverlay),
        rangeSelectionOverlayColor: WidgetStateProperty.resolveWith(
          _calendarOverlay,
        ),
        dayShape: const WidgetStatePropertyAll(CircleBorder()),
        yearShape: const WidgetStatePropertyAll(StadiumBorder()),
      ),
    ),
    child: child ?? const SizedBox.shrink(),
  );

  static Color? _calendarOverlay(Set<WidgetState> states) {
    if (states.contains(WidgetState.disabled)) return Colors.transparent;
    if (states.contains(WidgetState.pressed)) {
      return posGreen.withValues(alpha: .20);
    }
    if (states.contains(WidgetState.focused)) {
      return posGreen.withValues(alpha: .18);
    }
    if (states.contains(WidgetState.hovered)) {
      return posGreen.withValues(alpha: .10);
    }
    return Colors.transparent;
  }

  static ThemeData get pos => ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    scaffoldBackgroundColor: const Color(0xFF131916),
    hoverColor: posGreen.withValues(alpha: .06),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    expansionTileTheme: ExpansionTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      collapsedShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: const Color(0xFF34453A),
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: const TextStyle(color: Color(0xFFE5ECE6), fontSize: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      waitDuration: const Duration(milliseconds: 600),
    ),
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
