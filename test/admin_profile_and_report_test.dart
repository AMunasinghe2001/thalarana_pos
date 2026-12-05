import 'package:flutter_test/flutter_test.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/admin/data/admin_profile_model.dart';
import 'package:thalarana_pos/features/admin/services/daily_email_report_service.dart';

void main() {
  test('AdminProfile toJson and fromJson serialization works', () {
    const profile = AdminProfile(
      restaurantName: 'Thal Arana Restaurant',
      ownerName: 'Sunil Perera',
      ownerEmail: 'sunil@example.com',
      phone: '0771234567',
      reportRecipientEmail: 'accounts@example.com',
      dailyReportEnabled: true,
      dailyReportTime: '22:00',
      sendSales: true,
      sendExpenses: true,
      sendInventory: true,
    );

    final json = profile.toJson();
    final parsed = AdminProfile.fromJson(json);

    expect(parsed.restaurantName, 'Thal Arana Restaurant');
    expect(parsed.ownerName, 'Sunil Perera');
    expect(parsed.ownerEmail, 'sunil@example.com');
    expect(parsed.effectiveEmail, 'accounts@example.com');
    expect(parsed.dailyReportTime, '22:00');
    expect(json.containsKey('resend_api_key'), isFalse);
    expect(json.containsKey('admin_pin'), isFalse);
  });

  test('DailyEmailReportService generates valid structured HTML report', () {
    const profile = AdminProfile(
      restaurantName: 'Thal Arana Family Restaurant',
      ownerEmail: 'owner@thalarana.lk',
    );

    final report = BusinessReport.fromJson({
      'sales_cents': 1500000,
      'discount_cents': 20000,
      'income_cents': 50000,
      'expense_cents': 450000,
      'order_count': 18,
      'entry_count': 3,
      'entries': [],
      'order_types': [
        {'label': 'takeaway', 'count': 12, 'amount_cents': 1000000},
        {'label': 'dining', 'count': 6, 'amount_cents': 500000},
      ],
      'payments': [
        {'label': 'cash', 'count': 10, 'amount_cents': 800000},
        {'label': 'card', 'count': 8, 'amount_cents': 700000},
      ],
      'incomes': [
        {'label': 'Event service', 'count': 1, 'amount_cents': 50000},
      ],
      'expenses': [
        {'label': 'Vegetables', 'count': 2, 'amount_cents': 450000},
      ],
      'trend': [],
    });

    final topProducts = [
      ProductSales.fromJson({
        'item_name': 'Chicken Fried Rice',
        'quantity_sold': 14,
        'amount_cents': 1190000,
      }),
    ];

    final html = DailyEmailReportService.buildHtmlReport(
      profile: profile,
      report: report,
      date: DateTime.utc(2026, 11, 29),
      topProducts: topProducts,
    );

    expect(html.contains('THAL ARANA FAMILY RESTAURANT'), isTrue);
    expect(html.contains('2026-11-29'), isTrue);
    expect(html.contains('Chicken Fried Rice'), isTrue);
    expect(html.contains('Rs. 15000.00'), isTrue); // sales
    expect(html.contains('Rs. 4500.00'), isTrue); // expenses
    expect(html.contains('Vegetables'), isTrue);
  });
}
