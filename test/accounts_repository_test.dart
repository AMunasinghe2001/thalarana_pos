import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/features/accounts/data/accounts_repository.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';

void main() {
  Map<String, dynamic> emptyReport() => {
    'sales_cents': 0,
    'discount_cents': 0,
    'income_cents': 0,
    'expense_cents': 0,
    'order_count': 0,
    'entry_count': 0,
    'entries': [],
    'trend': [],
    'order_types': [],
    'payments': [],
  };

  test(
    'report and ledger RPCs send inclusive dates and integer cents without monetary rounding',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'test-public-key',
      );
      final requests = <String, Map<String, dynamic>>{};
      server.listen((request) async {
        requests[request.uri.path] =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode(
            request.uri.path.endsWith('get_business_report')
                ? emptyReport()
                : request.uri.path.endsWith('add_finance_entry')
                ? 'entry-id'
                : null,
          ),
        );
        await request.response.close();
      });
      try {
        final repository = AccountsRepository(client);
        final report = await repository.fetch(
          ReportRange.forPeriod(ReportPeriod.month, DateTime.utc(2024, 2, 14)),
        );
        expect(report.net, 0);
        expect(requests['/rest/v1/rpc/get_business_report'], {
          'p_start': '2024-02-01',
          'p_end': '2024-02-29',
          'p_bucket': 'day',
        });
        await repository.add(
          requestId: 'unique-request',
          date: DateTime.utc(2026, 11, 18),
          type: 'expense',
          cents: 10005,
          category: ' Electricity ',
          note: ' Bill ',
        );
        expect(requests['/rest/v1/rpc/add_finance_entry'], {
          'p_request_id': 'unique-request',
          'p_date': '2026-11-18',
          'p_type': 'expense',
          'p_amount_cents': 10005,
          'p_category': 'Electricity',
          'p_note': 'Bill',
          'p_payment_method': 'other',
        });
        await repository.voidEntry('entry-id');
        expect(requests['/rest/v1/rpc/void_finance_entry'], {
          'p_id': 'entry-id',
        });
      } finally {
        await client.dispose();
        await server.close(force: true);
      }
    },
  );

  test(
    'Today retries with a daily bucket against an older report RPC',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'test-public-key',
      );
      final buckets = <String>[];
      server.listen((request) async {
        final body =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        buckets.add(body['p_bucket'] as String);
        request.response.headers.contentType = ContentType.json;
        if (buckets.length == 1) {
          request.response.statusCode = HttpStatus.badRequest;
          request.response.write(
            jsonEncode({
              'code': 'P0001',
              'details': null,
              'hint': null,
              'message': 'Choose a valid report period (maximum 10 years)',
            }),
          );
        } else {
          request.response.write(jsonEncode(emptyReport()));
        }
        await request.response.close();
      });
      try {
        final repository = AccountsRepository(client);
        final report = await repository.fetch(
          ReportRange.forPeriod(ReportPeriod.day, DateTime.utc(2026, 11, 29)),
        );
        expect(report.orderCount, 0);
        expect(buckets, ['hour', 'day']);
      } finally {
        await client.dispose();
        await server.close(force: true);
      }
    },
  );
}
