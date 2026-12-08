import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Size a scrollable dialog list to its contents without consuming the whole
/// tablet viewport. Rows taller than the estimate remain reachable by scroll.
double posDialogListHeight(
  BuildContext context, {
  required int rowCount,
  required double estimatedRowHeight,
  double maxHeight = 380,
}) {
  final viewport =
      MediaQuery.sizeOf(context).height -
      MediaQuery.viewInsetsOf(context).bottom;
  final limit = (viewport * .46).clamp(96.0, maxHeight);
  return (rowCount * estimatedRowHeight).clamp(96.0, limit);
}

/// One motion and layout treatment for cashier dialogs. No repeating animation
/// is used, so rapid cashier actions and widget tests can settle immediately.
Future<T?> showPosDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  final dialogResult = showGeneralDialog<T>(
    context: context,
    // The framework's default barrier pop can dispose a focused TextField
    // before Android finishes closing its IME connection. We handle dismiss
    // taps below, after unfocusing, to keep form controllers alive long
    // enough for the keyboard transition to finish.
    barrierDismissible: false,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: .54),
    transitionDuration: Duration(milliseconds: reduceMotion ? 1 : 220),
    pageBuilder: (dialogContext, _, _) {
      final keyboardOpen = MediaQuery.viewInsetsOf(dialogContext).bottom > 0;
      final theme = Theme.of(dialogContext);
      void dismissFromBarrier() {
        FocusManager.instance.primaryFocus?.unfocus();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (dialogContext.mounted) {
            Navigator.of(dialogContext).maybePop();
          }
        });
      }

      return SafeArea(
        child: Theme(
          // AlertDialogs that use this shared entry point keep a safe inset
          // when a landscape-tablet keyboard leaves little vertical space.
          data: theme.copyWith(
            dialogTheme: DialogThemeData(
              insetPadding: EdgeInsets.symmetric(
                horizontal: keyboardOpen ? 16 : 24,
                vertical: keyboardOpen ? 8 : 20,
              ),
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (barrierDismissible)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: dismissFromBarrier,
                  ),
                ),
              Positioned.fill(child: Builder(builder: builder)),
            ],
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, _, child) {
      if (reduceMotion) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, .035),
            end: Offset.zero,
          ).animate(curved),
          child: ScaleTransition(
            scale: Tween<double>(begin: .96, end: 1).animate(curved),
            child: child,
          ),
        ),
      );
    },
  );
  // A few legacy callers own field controllers outside their dialog widget.
  // Navigator.pop completes the route Future before Android has finished the
  // reverse/IME animation, so keep that controller lease alive briefly.
  return dialogResult.then((result) async {
    await Future<void>.delayed(const Duration(milliseconds: 260));
    return result;
  });
}

class PosDialogHeader extends StatelessWidget {
  const PosDialogHeader({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onClose,
    this.accent,
    this.showCloseButton = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onClose;
  final Color? accent;
  final bool showCloseButton;

  @override
  Widget build(BuildContext context) {
    final palette = PosPalette.of(context);
    final color = accent ?? palette.accent;
    final compact =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.viewInsetsOf(context).bottom > 0;
    return Container(
      padding: EdgeInsets.all(compact ? 7 : 10),
      decoration: BoxDecoration(
        color: palette.bar,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: compact ? 42 : 48,
            height: compact ? 42 : 48,
            decoration: BoxDecoration(
              color: color.withValues(alpha: palette.dark ? .18 : .11),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: color.withValues(alpha: .32)),
            ),
            child: Icon(icon, color: color, size: 25),
          ),
          SizedBox(width: compact ? 8 : 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: palette.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          if (showCloseButton)
            IconButton(
              tooltip: 'Close',
              onPressed: onClose,
              constraints: BoxConstraints(
                minWidth: compact ? 44 : 48,
                minHeight: compact ? 44 : 48,
              ),
              icon: const Icon(Icons.close_rounded),
            ),
        ],
      ),
    );
  }
}

class PosDialogTile extends StatelessWidget {
  const PosDialogTile({
    super.key,
    required this.child,
    this.onTap,
    this.accent,
  });
  final Widget child;
  final VoidCallback? onTap;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final palette = PosPalette.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: accent == null
            ? palette.field
            : Color.alphaBlend(
                accent!.withValues(alpha: palette.dark ? .055 : .035),
                palette.field,
              ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: accent == null
              ? palette.border
              : accent!.withValues(alpha: palette.dark ? .42 : .32),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: palette.dark ? .08 : .035),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(onTap: onTap, child: child),
      ),
    );
  }
}
