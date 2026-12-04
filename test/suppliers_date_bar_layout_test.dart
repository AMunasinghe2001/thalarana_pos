import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thalarana_pos/features/accounts/data/business_report.dart';
import 'package:thalarana_pos/features/suppliers/data/supplier_repository.dart';
import 'package:thalarana_pos/features/suppliers/presentation/suppliers_page.dart';

class _SupplierRows extends SupplierRepository {
  _SupplierRows(super.client);

  final ranges = <ReportRange?>[];

  @override
  Future<List<Map<String, dynamic>>> fetchSuppliers() async => [
    {
      'id': 'supplier-1',
      'name': 'Sample supplier',
      'contact_name': '',
      'phone': '',
      'email': '',
      'address': '',
      'note': '',
      'balance_cents': 0,
      'is_active': true,
    },
  ];

  @override
  Future<List<Map<String, dynamic>>> fetchPurchases(
    String supplierId, {
    ReportRange? range,
  }) async {
    ranges.add(range);
    return [];
  }

  @override
  Future<List<Map<String, dynamic>>> fetchReturns(
    String supplierId, {
    ReportRange? range,
  }) async => [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  testWidgets(
    'supplier date filter is above both supplier panels and reloads',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(
      () => Supabase.initialize(
        url: 'https://example.supabase.co',
        publishableKey: 'test-key',
      ),
    );
      final repository = _SupplierRows(Supabase.instance.client);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: SuppliersPage(repository: repository))),
    );
      await tester.pumpAndSettle();

      final dateBar = tester.getRect(
        find.byKey(const ValueKey('admin_date_range_stepper')),
      );
      final supplierName = tester.getRect(find.text('Sample supplier').last);
      expect(dateBar.top, lessThan(supplierName.top));
      expect(dateBar.left, lessThan(supplierName.left));
      final before = repository.ranges.length;
      await tester.tap(find.text('This week'));
      await tester.pumpAndSettle();
      expect(repository.ranges.length, greaterThan(before));
      expect(tester.takeException(), isNull);
    },
  );
}
