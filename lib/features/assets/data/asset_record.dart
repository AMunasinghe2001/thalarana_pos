enum AssetStatus { active, underRepair, damaged, disposed }

class AssetCategory {
  const AssetCategory({
    required this.id,
    required this.name,
    required this.isActive,
    this.iconKey = 'category',
  });

  final String id;
  final String name;
  final bool isActive;
  final String iconKey;

  factory AssetCategory.fromJson(Map<String, dynamic> json) {
    final name = json['name'] as String;
    return AssetCategory(
      id: json['id'] as String,
      name: name,
      isActive: json['is_active'] as bool? ?? true,
      iconKey:
          json['icon_key'] as String? ?? _defaultAssetCategoryIconKey(name),
    );
  }
}

String _defaultAssetCategoryIconKey(String name) =>
    switch (name.toLowerCase()) {
      'kitchenware' => 'kitchenware',
      'appliances' => 'appliances',
      'furniture' => 'furniture',
      'pos & electronics' => 'pos',
      _ => 'category',
    };

extension AssetStatusDetails on AssetStatus {
  String get databaseValue => switch (this) {
    AssetStatus.active => 'active',
    AssetStatus.underRepair => 'under_repair',
    AssetStatus.damaged => 'damaged',
    AssetStatus.disposed => 'disposed',
  };

  String get label => switch (this) {
    AssetStatus.active => 'Active',
    AssetStatus.underRepair => 'Under Repair',
    AssetStatus.damaged => 'Damaged',
    AssetStatus.disposed => 'Disposed',
  };

  static AssetStatus fromDatabase(String value) => switch (value) {
    'under_repair' => AssetStatus.underRepair,
    'damaged' => AssetStatus.damaged,
    'disposed' => AssetStatus.disposed,
    _ => AssetStatus.active,
  };
}

class AssetRecord {
  const AssetRecord({
    required this.id,
    required this.name,
    required this.category,
    required this.quantity,
    required this.purchaseCost,
    this.paidAmount = 0,
    required this.status,
    this.purchaseDate,
    this.assetCode,
    this.notes,
  });

  final String id;
  final String name;
  final String category;
  final int quantity;

  /// Total historical purchase cost for this record, not unit cost.
  final double purchaseCost;
  final double paidAmount;
  double get outstandingAmount =>
      (purchaseCost - paidAmount).clamp(0, double.infinity);
  final DateTime? purchaseDate;
  final AssetStatus status;
  final String? assetCode;
  final String? notes;

  factory AssetRecord.fromJson(Map<String, dynamic> json) => AssetRecord(
    id: json['id'] as String,
    name: json['name'] as String,
    category: json['category'] as String,
    quantity: (json['quantity'] as num).toInt(),
    purchaseCost: (json['purchase_cost'] as num).toDouble(),
    paidAmount: (json['paid_amount'] as num?)?.toDouble() ?? 0,
    purchaseDate: json['purchase_date'] == null
        ? null
        : DateTime.parse(json['purchase_date'] as String),
    status: AssetStatusDetails.fromDatabase(json['status'] as String),
    assetCode: json['asset_code'] as String?,
    notes: json['notes'] as String?,
  );
}
