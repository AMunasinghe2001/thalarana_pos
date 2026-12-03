/// Retrieves every row from a stable, ordered, server-side filtered query.
/// Individual requests stay below the usual PostgREST row response cap.
Future<List<T>> fetchAllPages<T>(
  Future<List<T>> Function(int from, int to) page, {
  int pageSize = 500,
}) async {
  if (pageSize < 1) throw ArgumentError.value(pageSize, 'pageSize');
  final rows = <T>[];
  for (var offset = 0; ; offset += pageSize) {
    final batch = await page(offset, offset + pageSize - 1);
    rows.addAll(batch);
    if (batch.length < pageSize) return rows;
  }
}
