enum AssetStatus { active, underRepair, damaged, disposed }

class AssetCategory {
  const AssetCategory({
    required this.id,
    required this.name,
    required this.isActive,
  });

  final String id;
  final String name;
  final bool isActive;

  factory AssetCategory.fromJson(Map<String, dynamic> json) => AssetCategory(
    id: json['id'] as String,
    name: json['name'] as String,
    isActive: json['is_active'] as bool? ?? true,
  );
}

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
    purchaseDate: json['purchase_date'] == null
        ? null
        : DateTime.parse(json['purchase_date'] as String),
    status: AssetStatusDetails.fromDatabase(json['status'] as String),
    assetCode: json['asset_code'] as String?,
    notes: json['notes'] as String?,
  );
}
