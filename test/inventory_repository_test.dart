import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/features/inventory/data/inventory_repository.dart';

void main() {
  for (final allowed in [false, true]) {
    test(
      'category update ${allowed ? 'accepts returned row' : 'rejects an RLS-filtered empty result'}',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final client = SupabaseClient(
          'http://127.0.0.1:${server.port}',
          'test-public-key',
        );
        Map<String, dynamic>? payload;
        server.listen((request) async {
          payload =
              jsonDecode(await utf8.decoder.bind(request).join())
                  as Map<String, dynamic>;
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode(
              allowed
                  ? [
                      {'id': 'category-id'},
                    ]
                  : [],
            ),
          );
          await request.response.close();
        });
        try {
          final repository = InventoryRepository(client);
          if (allowed) {
            await repository.updateCategoryIcon('category-id', 'coffee');
          } else {
            await expectLater(
              repository.updateCategoryIcon('category-id', 'coffee'),
              throwsA(
                isA<PostgrestException>().having(
                  (e) => e.code,
                  'code',
                  'POS_CATEGORY_NOT_UPDATED',
                ),
              ),
            );
          }
          expect(payload, {'icon_key': 'coffee'});
        } finally {
          await client.dispose();
          await server.close(force: true);
        }
      },
    );
  }
}
