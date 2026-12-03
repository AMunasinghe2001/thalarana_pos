import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/admin/presentation/audit_log_page.dart';

void main() {
  test('audit query applies historical dates, category, search and cursor', () {
    final range = ReportRange.forPeriod(
      ReportPeriod.month,
      DateTime.utc(2025, 2, 12),
    );
    expect(
      auditLogPageParams(
        range: range,
        category: 'cash_shift',
        search: '  opening  ',
        before: {
          'event_at': '2025-02-05T12:00:00Z',
          'event_type': 'cash_shift_opened',
          'id': '00000000-0000-0000-0000-000000000001',
        },
      ),
      {
        'p_start': '2025-02-01',
        'p_end': '2025-02-28',
        'p_category': 'cash_shift',
        'p_search': 'opening',
        'p_limit': 101,
        'p_before_event_at': '2025-02-05T12:00:00Z',
        'p_before_event_type': 'cash_shift_opened',
        'p_before_id': '00000000-0000-0000-0000-000000000001',
      },
    );
  });
}
