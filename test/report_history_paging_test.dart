import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/features/accounts/data/accounts_repository.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/pos/data/repositories/unpaid_bill_repository.dart';

void main() {
  test(
    'finance report retrieves ledger rows beyond the first server page',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'test-key',
      );
      final requested = <String>[];
      server.listen((request) async {
        requested.add(
          request.uri.queryParameters['offset'] ??
              request.headers.value('range') ??
              '',
        );
        final start = int.parse(requested.last.split('-').first);
        final rows = [
          for (var index = start; index < 501 && index < start + 500; index++)
            {
              'id': 'entry-$index',
              'entry_date': '2026-12-01',
              'entry_type': 'expense',
              'amount': 12.34,
              'category': 'Supplies',
              'note': '',
              'created_at': '2026-12-01T12:00:00Z',
              'voided_at': null,
            },
        ];
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(rows));
        await request.response.close();
      });
      try {
        final entries = await AccountsRepository(client).fetchFinanceEntries(
          ReportRange.forPeriod(ReportPeriod.month, DateTime.utc(2026, 12, 2)),
        );
        expect(entries.length, 501);
        expect(entries.last.id, 'entry-500');
        expect(entries.last.amountCents, 1234);
        expect(requested, ['0', '500']);
      } finally {
        await client.dispose();
        await server.close(force: true);
      }
    },
  );

  test(
    'unpaid bill list retrieves rows beyond the first server page',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'test-key',
      );
      final requested = <String>[];
      server.listen((request) async {
        requested.add(
          request.uri.queryParameters['offset'] ??
              request.headers.value('range') ??
              '',
        );
        final start = int.parse(requested.last.split('-').first);
        final rows = [
          for (var index = start; index < 501 && index < start + 500; index++)
            {'id': 'bill-$index', 'created_at': '2026-12-01T12:00:00Z'},
        ];
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(rows));
        await request.response.close();
      });
      try {
        final bills = await UnpaidBillRepository(client).pending();
        expect(bills.length, 501);
        expect(bills.last['id'], 'bill-500');
        expect(requested, ['0', '500']);
      } finally {
        await client.dispose();
        await server.close(force: true);
      }
    },
  );
}
