import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../accounts/data/business_report.dart';
import '../data/admin_profile_model.dart';

class DailyEmailReportService {
  /// Generates clean, responsive HTML email styling for the daily restaurant report
  static String buildHtmlReport({
    required AdminProfile profile,
    required BusinessReport report,
    required DateTime date,
    List<ProductSales> topProducts = const [],
  }) {
    final dateStr = BusinessDate.iso(date);
    final totalSales = money(report.sales);
    final otherIncome = money(report.income);
    final totalIncome = money(report.sales + report.income);
    final totalExpenses = money(report.expense);
    final netBalance = money(report.net);
    final isNetPositive = report.net >= 0;

    final productRows = topProducts.isEmpty
        ? '<tr><td colspan="3" style="padding:12px;text-align:center;color:#888;">No sales recorded for this date.</td></tr>'
        : topProducts.take(8).map((p) {
            return '''
            <tr style="border-bottom:1px solid #eee;">
              <td style="padding:10px 12px;font-weight:600;color:#222;">${p.name}</td>
              <td style="padding:10px 12px;text-align:center;color:#555;">${p.quantity}</td>
              <td style="padding:10px 12px;text-align:right;font-weight:600;color:#26C778;">${money(p.amountCents)}</td>
            </tr>
            ''';
          }).join();

    final expenseRows = report.expenses.isEmpty
        ? '<tr><td colspan="3" style="padding:12px;text-align:center;color:#888;">No expenses recorded today.</td></tr>'
        : report.expenses.map((e) {
            return '''
            <tr style="border-bottom:1px solid #eee;">
              <td style="padding:10px 12px;font-weight:600;color:#333;">${e.label}</td>
              <td style="padding:10px 12px;text-align:center;color:#777;">${e.count}</td>
              <td style="padding:10px 12px;text-align:right;font-weight:600;color:#EAA263;">${money(e.amountCents)}</td>
            </tr>
            ''';
          }).join();

    final paymentRows = report.payments.isEmpty
        ? ''
        : report.payments.map((pm) {
            return '''
            <div style="flex:1;min-width:110px;background:#f8f9fa;padding:10px 14px;border-radius:8px;margin:4px;">
              <div style="font-size:11px;color:#777;text-transform:uppercase;">${pm.label}</div>
              <div style="font-size:15px;font-weight:700;color:#222;margin-top:2px;">${money(pm.amountCents)}</div>
              <div style="font-size:11px;color:#999;">${pm.count} orders</div>
            </div>
            ''';
          }).join();

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>Daily Business Report - $dateStr</title>
</head>
<body style="margin:0;padding:20px;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;background:#f4f6f8;color:#333;">
  <div style="max-width:640px;margin:0 auto;background:#ffffff;border-radius:14px;overflow:hidden;box-shadow:0 4px 16px rgba(0,0,0,0.06);border:1px solid #e1e4e8;">
    
    <!-- Header -->
    <div style="background:#19211C;color:#ffffff;padding:24px 28px;border-bottom:3px solid #26C778;">
      <h1 style="margin:0;font-size:22px;letter-spacing:1px;font-weight:800;color:#26C778;">${profile.restaurantName.toUpperCase()}</h1>
      <div style="margin-top:6px;font-size:13px;color:#A2B2A7;">
        Daily Financial &amp; Operations Summary &bull; <strong>$dateStr</strong>
      </div>
    </div>

    <div style="padding:24px 28px;">
      
      <!-- Key Metrics Cards -->
      <div style="display:flex;flex-wrap:wrap;gap:12px;margin-bottom:24px;">
        <div style="flex:1;min-width:130px;background:#F0FDF4;border:1px solid #BBF7D0;padding:14px;border-radius:10px;">
          <div style="font-size:11px;color:#166534;font-weight:600;text-transform:uppercase;">Net Sales</div>
          <div style="font-size:20px;font-weight:800;color:#15803D;margin-top:4px;">$totalSales</div>
          <div style="font-size:11px;color:#4ade80;">${report.orderCount} orders</div>
        </div>

        <div style="flex:1;min-width:130px;background:#FFF7ED;border:1px solid #FFEDD5;padding:14px;border-radius:10px;">
          <div style="font-size:11px;color:#9A3412;font-weight:600;text-transform:uppercase;">Expenses</div>
          <div style="font-size:20px;font-weight:800;color:#C2410C;margin-top:4px;">$totalExpenses</div>
          <div style="font-size:11px;color:#fb923c;">${report.entries.length} records</div>
        </div>

        <div style="flex:1;min-width:130px;background:${isNetPositive ? '#ECFDF5' : '#FEF2F2'};border:1px solid ${isNetPositive ? '#A7F3D0' : '#FECACA'};padding:14px;border-radius:10px;">
          <div style="font-size:11px;color:${isNetPositive ? '#065F46' : '#991B1B'};font-weight:600;text-transform:uppercase;">Net Balance</div>
          <div style="font-size:20px;font-weight:800;color:${isNetPositive ? '#047857' : '#DC2626'};margin-top:4px;">$netBalance</div>
          <div style="font-size:11px;color:${isNetPositive ? '#34d399' : '#f87171'};">${isNetPositive ? 'Profit / Gain' : 'Deficit'}</div>
        </div>
      </div>

      <!-- Payment Mix -->
      <div style="margin-bottom:24px;">
        <div style="font-size:14px;font-weight:700;color:#111;margin-bottom:8px;">Payment Breakdown</div>
        <div style="display:flex;flex-wrap:wrap;">
          $paymentRows
        </div>
      </div>

      <!-- Expenses by Category -->
      <div style="margin-bottom:24px;">
        <div style="font-size:14px;font-weight:700;color:#111;margin-bottom:10px;">Expenses &amp; Pay-outs</div>
        <table style="width:100%;border-collapse:collapse;font-size:13px;border:1px solid #eee;border-radius:8px;overflow:hidden;">
          <thead>
            <tr style="background:#f8f9fa;text-align:left;color:#666;">
              <th style="padding:10px 12px;">Category</th>
              <th style="padding:10px 12px;text-align:center;">Count</th>
              <th style="padding:10px 12px;text-align:right;">Amount</th>
            </tr>
          </thead>
          <tbody>
            $expenseRows
          </tbody>
        </table>
      </div>

      <!-- Best Selling Items -->
      <div style="margin-bottom:24px;">
        <div style="font-size:14px;font-weight:700;color:#111;margin-bottom:10px;">Top Selling Items</div>
        <table style="width:100%;border-collapse:collapse;font-size:13px;border:1px solid #eee;border-radius:8px;overflow:hidden;">
          <thead>
            <tr style="background:#f8f9fa;text-align:left;color:#666;">
              <th style="padding:10px 12px;">Item Name</th>
              <th style="padding:10px 12px;text-align:center;">Qty</th>
              <th style="padding:10px 12px;text-align:right;">Total</th>
            </tr>
          </thead>
          <tbody>
            $productRows
          </tbody>
        </table>
      </div>

      <!-- Footer Info -->
      <div style="margin-top:32px;padding-top:16px;border-top:1px solid #eee;text-align:center;font-size:11px;color:#888;">
        Sent automatically by <strong>${profile.restaurantName} POS System</strong>.<br>
        For inquiries or adjustments, login to the POS Admin Terminal.
      </div>

    </div>
  </div>
</body>
</html>
''';
  }

  /// Sends the daily summary email directly via Resend API (or compatible REST mailer)
  static Future<bool> sendReportEmail({
    required AdminProfile profile,
    required BusinessReport report,
    required DateTime date,
    List<ProductSales> topProducts = const [],
    String? overrideApiKey,
  }) async {
    final apiKey = (overrideApiKey ?? profile.resendApiKey).trim();
    final toEmail = profile.effectiveEmail;

    if (toEmail.isEmpty) {
      throw ArgumentError('Recipient email is not configured in Admin Profile.');
    }

    if (apiKey.isEmpty) {
      throw ArgumentError(
        'Resend API key is missing. Add your free Resend key in Admin Profile.',
      );
    }

    final dateStr = BusinessDate.iso(date);
    final htmlContent = buildHtmlReport(
      profile: profile,
      report: report,
      date: date,
      topProducts: topProducts,
    );

    final response = await http.post(
      Uri.parse('https://api.resend.com/emails'),
      headers: {
        'Authorization': 'Bearer $apiKey',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'from': '${profile.restaurantName} <onboarding@resend.dev>',
        'to': [toEmail],
        'subject': '📊 Daily Business Report ($dateStr) - ${profile.restaurantName}',
        'html': htmlContent,
      }),
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return true;
    } else {
      final errBody = response.body;
      throw Exception('Failed to send email (${response.statusCode}): $errBody');
    }
  }
}
