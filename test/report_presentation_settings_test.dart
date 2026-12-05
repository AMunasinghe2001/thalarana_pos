import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:thalarana_pos/features/admin/presentation/reports/report_widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'report logo uses square artwork crop and respects visibility',
    () async {
      final logo = await reportPdfLogo(true);
      expect(logo, isNotNull);
      final artwork = img.decodeImage(logo!.bytes);
      expect(artwork, isNotNull);
      expect(artwork!.width, artwork.height);
      expect(artwork.width, greaterThan(500));
      expect(await reportPdfLogo(false), isNull);
    },
  );

  test('report settings round trip uses one persisted configuration', () {
    const settings = ReportPresentationSettings(
      chartsEnabled: false,
      chartPlacement: 'separate',
      showLogo: false,
      headerTitle: 'CUSTOM HEADER',
      headerSubtitle: 'Monthly accounts',
      footerNote: 'Approved by owner',
    );
    final restored = ReportPresentationSettings.fromJson(settings.toJson());
    expect(restored.chartsEnabled, isFalse);
    expect(restored.chartPlacement, 'separate');
    expect(restored.showLogo, isFalse);
    expect(restored.displayTitle, 'CUSTOM HEADER');
    expect(restored.headerSubtitle, 'Monthly accounts');
    expect(restored.footerNote, 'Approved by owner');
  });

  test('unknown chart placement falls back to the shared inline layout', () {
    final settings = ReportPresentationSettings.fromJson({
      'report_chart_placement': 'unexpected',
    });
    expect(settings.chartPlacement, 'inline');
    expect(settings.displayTitle, 'THAL ARANA RESTAURANT');
  });
}
