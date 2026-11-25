import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/pos/data/models/pending_order_batch.dart';

void main() {
  final firstTime = DateTime.utc(2026, 11, 26, 2);
  final secondTime = firstTime.add(const Duration(minutes: 10));

  Map<String, dynamic> line(String name, int quantity) => {
    'name': name,
    'quantity': quantity,
    'modifiers': <dynamic>[],
  };

  test('keeps original and later portions in arrival order', () {
    final original = PendingOrderBatch.initial([line('Kottu', 1)], firstTime);
    final update = PendingOrderBatch.difference(
      [line('Kottu', 1)],
      [line('Kottu', 2), line('Rice', 1)],
      secondTime,
    )!;

    expect(original['source'], 'original');
    expect(original['changes'], [
      {'kind': 'add', 'name': 'Kottu', 'quantity': 1, 'modifiers': []},
    ]);
    expect(update['source'], 'update');
    expect(update['at'], secondTime.toIso8601String());
    expect(update['changes'], [
      {'kind': 'add', 'name': 'Kottu', 'quantity': 1, 'modifiers': []},
      {'kind': 'add', 'name': 'Rice', 'quantity': 1, 'modifiers': []},
    ]);
  });

  test('after issue only the newly added portion needs preparation', () {
    final update = PendingOrderBatch.difference(
      [line('Kottu', 2)],
      [line('Kottu', 3)],
      secondTime,
    )!;
    expect(update['changes'], [
      {'kind': 'add', 'name': 'Kottu', 'quantity': 1, 'modifiers': []},
    ]);
  });

  test('reductions are shown as removals without repeating old portions', () {
    final update = PendingOrderBatch.difference(
      [line('Kottu', 2)],
      [line('Kottu', 1)],
      secondTime,
    )!;
    expect(update['changes'], [
      {'kind': 'remove', 'name': 'Kottu', 'quantity': 1, 'modifiers': []},
    ]);
    expect(
      PendingOrderBatch.difference(
        [line('Kottu', 1)],
        [line('Kottu', 1)],
        secondTime,
      ),
      isNull,
    );
  });
}
