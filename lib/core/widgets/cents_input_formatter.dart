import 'package:flutter/services.dart';

/// Reads each typed digit as the next cent: 5 -> 0.05, 50 -> 0.50.
class CentsInputFormatter extends TextInputFormatter {
  const CentsInputFormatter();

  static const _maxCents = 9999999999;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final cents = int.tryParse(digits) ?? 0;
    if (cents > _maxCents) return oldValue;
    final text = '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
