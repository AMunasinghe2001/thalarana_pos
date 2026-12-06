import 'package:flutter/material.dart';

class AssetCategoryIconOption {
  const AssetCategoryIconOption(this.key, this.label, this.icon);

  final String key;
  final String label;
  final IconData icon;
}

const assetCategoryIconOptions = <AssetCategoryIconOption>[
  AssetCategoryIconOption('category', 'General', Icons.category_outlined),
  AssetCategoryIconOption(
    'kitchenware',
    'Kitchenware',
    Icons.soup_kitchen_outlined,
  ),
  AssetCategoryIconOption('appliances', 'Appliances', Icons.kitchen_outlined),
  AssetCategoryIconOption('fridge', 'Fridges', Icons.kitchen),
  AssetCategoryIconOption('cookware', 'Cookware', Icons.coffee_maker_outlined),
  AssetCategoryIconOption('furniture', 'Furniture', Icons.chair_outlined),
  AssetCategoryIconOption('table', 'Tables', Icons.table_restaurant_outlined),
  AssetCategoryIconOption(
    'pos',
    'POS & Electronics',
    Icons.point_of_sale_outlined,
  ),
  AssetCategoryIconOption('printer', 'Printers', Icons.print_outlined),
  AssetCategoryIconOption('tools', 'Tools & Repair', Icons.build_outlined),
  AssetCategoryIconOption(
    'cleaning',
    'Cleaning',
    Icons.cleaning_services_outlined,
  ),
  AssetCategoryIconOption('storage', 'Storage', Icons.inventory_2_outlined),
];

IconData assetCategoryIcon(String key) =>
    assetCategoryIconOptions
        .where((option) => option.key == key)
        .firstOrNull
        ?.icon ??
    Icons.category_outlined;

String defaultAssetCategoryIconKey(String name) => switch (name.toLowerCase()) {
  'kitchenware' => 'kitchenware',
  'appliances' => 'appliances',
  'furniture' => 'furniture',
  'pos & electronics' => 'pos',
  _ => 'category',
};
