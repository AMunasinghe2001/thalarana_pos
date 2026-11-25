import 'dart:convert';

/// Preparation changes are retained in arrival order until they are issued.
abstract final class PendingOrderBatch {
  static Map<String, dynamic> initial(List<dynamic> lines, DateTime at) => {
    'at': at.toUtc().toIso8601String(),
    'source': 'original',
    'changes': [
      for (final raw in lines)
        _change(
          raw as Map<String, dynamic>,
          'add',
          (raw['quantity'] as num).toInt(),
        ),
    ],
  };

  static Map<String, dynamic>? difference(
    List<dynamic> oldLines,
    List<dynamic> newLines,
    DateTime at,
  ) {
    String key(Map<String, dynamic> line) {
      final modifiers =
          ((line['modifiers'] as List?) ?? const [])
              .map((raw) => raw as Map<String, dynamic>)
              .map((modifier) => '${modifier['id']}:${modifier['quantity']}')
              .toList()
            ..sort();
      return '${line['name']}|${jsonEncode(modifiers)}';
    }

    final oldByKey = <String, int>{};
    final newByKey = <String, int>{};
    for (final raw in oldLines) {
      final line = raw as Map<String, dynamic>;
      oldByKey.update(
        key(line),
        (count) => count + (line['quantity'] as num).toInt(),
        ifAbsent: () => (line['quantity'] as num).toInt(),
      );
    }
    for (final raw in newLines) {
      final line = raw as Map<String, dynamic>;
      newByKey.update(
        key(line),
        (count) => count + (line['quantity'] as num).toInt(),
        ifAbsent: () => (line['quantity'] as num).toInt(),
      );
    }
    final changes = <Map<String, dynamic>>[];
    final removedKeys = <String>{};
    for (final raw in oldLines) {
      final line = raw as Map<String, dynamic>;
      final id = key(line);
      if (!removedKeys.add(id)) continue;
      final removed = (oldByKey[id] ?? 0) - (newByKey[id] ?? 0);
      if (removed > 0) {
        changes.add(_change(line, 'remove', removed));
      }
    }
    final addedKeys = <String>{};
    for (final raw in newLines) {
      final line = raw as Map<String, dynamic>;
      final id = key(line);
      if (!addedKeys.add(id)) continue;
      final added = (newByKey[id] ?? 0) - (oldByKey[id] ?? 0);
      if (added > 0) {
        changes.add(_change(line, 'add', added));
      }
    }
    if (changes.isEmpty) return null;
    return {
      'at': at.toUtc().toIso8601String(),
      'source': 'update',
      'changes': changes,
    };
  }

  static Map<String, dynamic> _change(
    Map<String, dynamic> line,
    String kind,
    int quantity,
  ) => {
    'kind': kind,
    'name': line['name'],
    'quantity': quantity,
    'modifiers': line['modifiers'] ?? const [],
  };
}
