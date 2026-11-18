/// Stable Sri Lankan receipt/report display, regardless of the tablet timezone.
String sriLankaDateTime(DateTime timestamp) => timestamp
    .toUtc()
    .add(const Duration(hours: 5, minutes: 30))
    .toIso8601String()
    .substring(0, 16)
    .replaceFirst('T', ' ');
