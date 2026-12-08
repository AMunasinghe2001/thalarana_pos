import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract final class AppThemeMode {
  static const _key = 'pos_theme_mode';
  static final selected = ValueNotifier<ThemeMode>(ThemeMode.dark);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    selected.value = switch (prefs.getString(_key)) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
  }

  static Future<void> set(ThemeMode mode) async {
    selected.value = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, mode.name);
  }
}

class PosPalette {
  const PosPalette({required this.dark});
  final bool dark;
  static PosPalette of(BuildContext context) =>
      PosPalette(dark: Theme.of(context).brightness == Brightness.dark);
  Color get canvas => dark ? const Color(0xFF131916) : const Color(0xFFF4F7F3);
  Color get panel => dark ? const Color(0xFF202623) : Colors.white;
  Color get bar => dark ? const Color(0xFF19211C) : const Color(0xFFEAF1EB);
  Color get field => dark ? const Color(0xFF151C18) : const Color(0xFFF7FAF7);
  Color get muted => dark ? const Color(0xFF99A69B) : const Color(0xFF52675A);
  Color get accent => dark ? const Color(0xFF26C778) : const Color(0xFF087A48);
  Color get onAccent => dark ? const Color(0xFF102418) : Colors.white;
  Color get border => dark ? const Color(0xFF3B4940) : const Color(0xFFD5E0D6);
  Color get tileTop => dark ? const Color(0xFF343A36) : const Color(0xFFE9F1EA);
  Color get tileBottom =>
      dark ? const Color(0xFF292E2A) : const Color(0xFFF8FAF7);
  Color get tileSelectedTop =>
      dark ? const Color(0xFF344C3C) : const Color(0xFFD8EBDD);
  Color get tileSelectedBottom =>
      dark ? const Color(0xFF25362B) : const Color(0xFFEAF6EC);
}

abstract final class AppTheme {
  static const posGreen = Color(0xFF26C778);
  static const posPanel = Color(0xFF202623);

  /// Consistent, touch-friendly actions throughout the Admin workspace.
  static ThemeData adminControls(ThemeData base) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    const size = WidgetStatePropertyAll(Size(0, 44));
    const padding = WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 14),
    );
    return base.copyWith(
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: size,
          padding: padding,
          shape: WidgetStatePropertyAll(shape),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: size,
          padding: padding,
          shape: WidgetStatePropertyAll(shape),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: size,
          padding: padding,
          shape: WidgetStatePropertyAll(shape),
        ),
      ),
      iconButtonTheme: const IconButtonThemeData(
        style: ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(44, 44))),
      ),
    );
  }

  /// Shared calendar palette. Individual controls retain shaped hover,
  /// pressed and keyboard feedback, including the custom month/year button.
  static Widget datePickerBuilder(BuildContext context, Widget? child) => Theme(
    data: Theme.of(context).copyWith(
      datePickerTheme: DatePickerThemeData(
        backgroundColor: PosPalette.of(context).panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        headerBackgroundColor: PosPalette.of(context).bar,
        headerForegroundColor: Theme.of(context).colorScheme.onSurface,
        subHeaderForegroundColor: PosPalette.of(context).accent,
        toggleButtonTextStyle: TextStyle(
          color: PosPalette.of(context).accent,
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

  /// Flutter's landscape range calendar defaults to a fullscreen surface.
  /// Keep that calendar design inside the inset modal frame used elsewhere in
  /// the tablet workspace so the page remains visible around it.
  static Widget dateRangePickerBuilder(BuildContext context, Widget? child) {
    final media = MediaQuery.of(context);
    final dialogWidth = media.size.width >= 900
        ? media.size.width * .60
        : media.size.width - 32;
    // On tablet the range picker reads best aligned to the top edge, with the
    // workspace clearly visible on both sides.
    const verticalInset = 0.0;
    final size = Size(dialogWidth, media.size.height - verticalInset * 2);
    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: MediaQuery(
          data: media.copyWith(size: size),
          child: datePickerBuilder(context, child),
        ),
      ),
    );
  }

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
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Color(0xFF3D300B),
      contentTextStyle: TextStyle(
        color: Color(0xFFFFF3D6),
        fontWeight: FontWeight.w600,
      ),
      actionTextColor: Color(0xFFFFD166),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFF151C18),
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFF3B4940)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: posGreen, width: 1.6),
      ),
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
      elevation: 18,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Color(0xFF3B4940)),
      ),
    ),
  );
  static ThemeData get light {
    const palette = PosPalette(dark: false);
    final scheme = ColorScheme.fromSeed(
      seedColor: palette.accent,
      brightness: Brightness.light,
      primary: palette.accent,
      surface: palette.panel,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.canvas,
      appBarTheme: AppBarTheme(
        backgroundColor: palette.bar,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Color(0xFF493300),
        contentTextStyle: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
        actionTextColor: Color(0xFFFFD166),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.panel,
        surfaceTintColor: Colors.transparent,
        elevation: 18,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: palette.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.field,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: palette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: palette.accent, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: palette.accent,
          foregroundColor: palette.onAccent,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
    );
  }
}
