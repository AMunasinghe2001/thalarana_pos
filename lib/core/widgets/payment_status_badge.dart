import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A consistently visible paid/unpaid indicator for orders and receipts.
class PaymentStatusBadge extends StatelessWidget {
  const PaymentStatusBadge({
    super.key,
    required this.paid,
    this.paymentMethod,
    this.compact = false,
  });

  final bool paid;
  final String? paymentMethod;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final palette = PosPalette.of(context);
    final color = paid
        ? palette.accent
        : (palette.dark ? const Color(0xFFFFC857) : const Color(0xFF995000));
    final method = paymentMethod?.trim();
    final label = paid && method != null && method.isNotEmpty
        ? 'PAID · ${method.toUpperCase()}'
        : paid
        ? 'PAID'
        : 'UNPAID';
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 5 : 6,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: palette.dark ? .18 : .11),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: .55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            paid ? Icons.check_circle_outline_rounded : Icons.schedule_rounded,
            size: compact ? 14 : 16,
            color: color,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: compact ? 10 : 11,
              fontWeight: FontWeight.w900,
              letterSpacing: .35,
            ),
          ),
        ],
      ),
    );
  }
}
