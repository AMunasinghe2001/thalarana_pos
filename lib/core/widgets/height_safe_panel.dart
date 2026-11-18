import 'package:flutter/material.dart';

/// Keep a useful panel height when the keyboard or a short landscape window
/// reduces the viewport. Normal-sized panels retain their own list scrolling.
class HeightSafePanel extends StatelessWidget {
  const HeightSafePanel({
    super.key,
    required this.minHeight,
    required this.child,
  });

  final double minHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => constraints.maxHeight < minHeight
        ? SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: SizedBox(height: minHeight, child: child),
          )
        : child,
  );
}
