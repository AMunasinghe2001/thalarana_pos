import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/core/data/paged_fetch.dart';

void main() {
  test('fetches every page beyond a server row cap', () async {
    final source = List.generate(1201, (index) => index);
    final ranges = <(int, int)>[];
    final rows = await fetchAllPages<int>((from, to) async {
      ranges.add((from, to));
      return source.skip(from).take(to - from + 1).toList();
    });

    expect(rows, source);
    expect(ranges, [(0, 499), (500, 999), (1000, 1499)]);
  });

  test('requests one extra page when the last page is full', () async {
    final source = List.generate(500, (index) => index);
    var calls = 0;
    final rows = await fetchAllPages<int>((from, to) async {
      calls++;
      return source.skip(from).take(to - from + 1).toList();
    });
    expect(rows, source);
    expect(calls, 2);
  });
}
