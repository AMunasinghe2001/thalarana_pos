/// Normalizes legacy brand spelling at display boundaries while preserving
/// user-defined branch or restaurant names.
String displayBusinessName(String? value) {
  final name = value?.trim() ?? '';
  if (name.isEmpty) return 'Thal Arana Restaurant';
  if (RegExp(
    r'^Thalarana\s+Rice\s*&\s*Koththu$',
    caseSensitive: false,
  ).hasMatch(name)) {
    return 'Thal Arana Restaurant';
  }
  return name.replaceAll(
    RegExp('Thalarana', caseSensitive: false),
    'Thal Arana',
  );
}
