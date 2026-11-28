import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/features/inventory/data/inventory_repository.dart';

void main() {
  test('stock receipt with a new price uses the atomic RPC', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'test-public-key',
    );
    String? path;
    Map<String, dynamic>? payload;
    server.listen((request) async {
      path = request.uri.path;
      payload =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      request.response.headers.contentType = ContentType.json;
      request.response.write('35');
      await request.response.close();
    });
    try {
      final result = await InventoryRepository(
        client,
      ).addStock('item-id', 5, newSellingPrice: 275.50);
      expect(result, 35);
      expect(path, '/rest/v1/rpc/add_item_stock_with_price');
      expect(payload, {
        'p_item_id': 'item-id',
        'p_quantity': 5,
        'p_new_price': 275.5,
      });
    } finally {
      await client.dispose();
      await server.close(force: true);
    }
  });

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
