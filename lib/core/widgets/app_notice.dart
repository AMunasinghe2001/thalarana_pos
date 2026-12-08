import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// High-contrast inline feedback for warnings and errors.
///
/// Unlike a bare coloured [Text], this remains readable in both workspace
/// themes and gives important messages a recognisable visual shape.
enum AppNoticeTone { info, success, warning, error }

class AppNotice extends StatelessWidget {
  const AppNotice({
    super.key,
    required this.message,
    this.tone = AppNoticeTone.warning,
    this.compact = false,
    this.action,
  });

  final String message;
  final AppNoticeTone tone;
  final bool compact;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final palette = PosPalette.of(context);
    final color = switch (tone) {
      AppNoticeTone.info => palette.accent,
      AppNoticeTone.success => palette.accent,
      AppNoticeTone.warning =>
        palette.dark ? const Color(0xFFFFC857) : const Color(0xFF995000),
      AppNoticeTone.error =>
        palette.dark ? const Color(0xFFFF8A80) : const Color(0xFFB42318),
    };
    final icon = switch (tone) {
      AppNoticeTone.info => Icons.info_outline_rounded,
      AppNoticeTone.success => Icons.check_circle_outline_rounded,
      AppNoticeTone.warning => Icons.warning_amber_rounded,
      AppNoticeTone.error => Icons.error_outline_rounded,
    };
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 12,
        vertical: compact ? 8 : 10,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: palette.dark ? .16 : .10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: .55)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: compact ? 18 : 20, color: color),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: color,
                fontSize: compact ? 12 : 13,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
          if (action != null) ...[const SizedBox(width: 8), action!],
        ],
      ),
    );
  }
}
