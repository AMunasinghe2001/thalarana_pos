import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/orders/presentation/order_change_history.dart';

void main() {
  test('explains an item replacement and total change', () {
    final changes = describeUnpaidEdit({
      'previous_state': {
        'display_items': [{'name': 'Chicken Kottu', 'quantity': 1, 'modifiers': []}],
        'discount_amount': 0,
        'total_amount': 850,
      },
      'updated_state': {
        'display_items': [{'name': 'Chicken Rice', 'quantity': 1, 'modifiers': []}],
        'discount_amount': 0,
        'total_amount': 700,
      },
    });
    expect(changes, contains('Changed Chicken Kottu x1 to Chicken Rice x1'));
    expect(changes, contains('Total Rs. 850.00 → Rs. 700.00'));
  });

  test('explains portions increasing and decreasing', () {
    final changes = describeUnpaidEdit({
      'previous_state': {
        'display_items': [{'name': 'Rice', 'quantity': 2, 'modifiers': []}],
        'discount_amount': 0,
        'total_amount': 700,
      },
      'updated_state': {
        'display_items': [{'name': 'Rice', 'quantity': 1, 'modifiers': []}],
        'discount_amount': 0,
        'total_amount': 350,
      },
    });
    expect(changes, contains('Rice portions 2 → 1'));
  });
}
