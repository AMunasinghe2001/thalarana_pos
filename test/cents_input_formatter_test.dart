import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/widgets/cents_input_formatter.dart';

void main() {
  const formatter = CentsInputFormatter();

  TextEditingValue value(String text) => TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );

  test('digits advance from cents without clearing the initial zero', () {
    var current = value('0.00');
    for (final expected in ['0.05', '0.50', '5.00', '50.00']) {
      current = formatter.formatEditUpdate(
        current,
        value('${current.text}${expected == '0.05' ? '5' : '0'}'),
      );
      expect(current.text, expected);
      expect(current.selection.baseOffset, current.text.length);
    }
    current = formatter.formatEditUpdate(current, value('50.0'));
    expect(current.text, '5.00');
  });

  test(
    'pasted decimal amount keeps cents and oversized amount is rejected',
    () {
      expect(
        formatter.formatEditUpdate(value('0.00'), value('45.50')).text,
        '45.50',
      );
      expect(
        formatter.formatEditUpdate(value('0.00'), value('100000000.00')).text,
        '0.00',
      );
    },
  );
}
