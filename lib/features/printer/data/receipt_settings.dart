import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/utils/business_name.dart';

enum ReceiptLayout { classic, itemized }

class ReceiptSettings {
  const ReceiptSettings({
    this.storeName = 'Thal Arana Restaurant',
    this.address = '',
    this.phone = '',
    this.header = '',
    this.footer = 'Thank you, come again!',
    this.showLogo = false,
    this.layout = ReceiptLayout.classic,
    this.printKot = true,
    this.kotTitle = 'KITCHEN ORDER (KOT)',
    this.kotNotes = '',
  });

  final String storeName;
  final String address;
  final String phone;
  final String header;
  final String footer;
  final bool showLogo;
  final ReceiptLayout layout;
  final bool printKot;
  final String kotTitle;
  final String kotNotes;

  Map<String, Object> toJson() => {
    'store_name': storeName,
    'address': address,
    'phone': phone,
    'header': header,
    'footer': footer,
    'show_logo': showLogo,
    'layout': layout.name,
    'print_kot': printKot,
    'kot_title': kotTitle,
    'kot_notes': kotNotes,
  };

  factory ReceiptSettings.fromJson(Map<String, dynamic> json) {
    final layoutName = json['layout'];
    return ReceiptSettings(
      storeName: displayBusinessName(
        _string(json['store_name'], 'Thal Arana Restaurant'),
      ),
      address: _string(json['address'], ''),
      phone: _string(json['phone'], ''),
      header: _string(json['header'], ''),
      footer: _string(json['footer'], 'Thank you, come again!'),
      showLogo: json['show_logo'] == true,
      layout: ReceiptLayout.values.firstWhere(
        (value) => value.name == layoutName,
        orElse: () => ReceiptLayout.classic,
      ),
      printKot: json['print_kot'] != false,
      kotTitle: _string(json['kot_title'], 'KITCHEN ORDER (KOT)'),
      kotNotes: _string(json['kot_notes'], ''),
    );
  }

  static String _string(Object? value, String fallback) =>
      value is String ? value : fallback;
}

class ReceiptSettingsRepository {
  const ReceiptSettingsRepository();
  static const _key = 'receipt_design_v1';

  Future<ReceiptSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return const ReceiptSettings();
    try {
      return ReceiptSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const ReceiptSettings();
    }
  }

  Future<void> save(ReceiptSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_key, jsonEncode(settings.toJson()))) {
      throw StateError('Could not save receipt design on this device.');
    }
  }
}
