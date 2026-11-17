import 'package:flutter/material.dart';

class CategoryIconChoice {
  const CategoryIconChoice(
    this.key,
    this.label,
    this.icon, {
    this.group = 'Meals',
    this.keywords = '',
  });
  final String key, label;
  final String group, keywords;
  final IconData icon;
}

/// Stable persisted keys with constant fallback glyphs. CategorySymbol renders
/// dedicated vector artwork for regional dishes that Material cannot represent.
/// Do not rename keys already stored in Supabase.
abstract final class CategoryIcons {
  static const defaultKey = 'food';
  static const choices = [
    CategoryIconChoice('food', 'Food', Icons.restaurant_rounded),
    CategoryIconChoice('rice', 'Rice', Icons.rice_bowl_rounded),
    CategoryIconChoice(
      'noodles',
      'Noodles',
      Icons.ramen_dining_rounded,
      keywords: 'noodles නූඩ්ල්ස්',
    ),
    CategoryIconChoice(
      'koththu',
      'Koththu',
      Icons.dinner_dining_rounded,
      keywords: 'kottu kothu කොත්තු',
    ),
    CategoryIconChoice(
      'fried_rice',
      'Fried rice',
      Icons.rice_bowl_outlined,
      keywords: 'rice බත් රයිස්',
    ),
    CategoryIconChoice(
      'rice_curry',
      'Rice & curry',
      Icons.rice_bowl_rounded,
      keywords: 'rice lunch curry බත්',
    ),
    CategoryIconChoice(
      'biryani',
      'Biryani',
      Icons.rice_bowl_outlined,
      keywords: 'biriyani බිරියානි',
    ),
    CategoryIconChoice(
      'meal_pack',
      'Meal packs',
      Icons.takeout_dining_rounded,
      keywords: 'lunch takeaway parcel පැකට්',
    ),
    CategoryIconChoice(
      'roti',
      'Roti / paratha',
      Icons.breakfast_dining_outlined,
      group: 'Bakery & snacks',
      keywords: 'rotti godamba රොටි පරාටා',
    ),
    CategoryIconChoice(
      'hoppers',
      'Hoppers',
      Icons.egg_alt_rounded,
      keywords: 'appa egg ආප්ප',
    ),
    CategoryIconChoice(
      'string_hoppers',
      'String hoppers',
      Icons.ramen_dining_outlined,
      keywords: 'indiappa ඉඳිආප්ප',
    ),
    CategoryIconChoice(
      'pittu',
      'Pittu',
      Icons.view_week_rounded,
      keywords: 'puttu පිට්ටු',
    ),
    CategoryIconChoice(
      'curry',
      'Curries',
      Icons.soup_kitchen_outlined,
      keywords: 'gravy ව්‍යංජන කරි',
    ),
    CategoryIconChoice(
      'egg',
      'Egg dishes',
      Icons.egg_rounded,
      keywords: 'omelette බිත්තර',
    ),
    CategoryIconChoice(
      'devilled',
      'Devilled dishes',
      Icons.local_fire_department_rounded,
      keywords: 'devil devilled spicy chicken fish prawns ඩෙවල් සැර',
    ),
    CategoryIconChoice(
      'chicken',
      'Chicken dishes',
      Icons.restaurant_rounded,
      keywords: 'කුකුල් chicken meat',
    ),
    CategoryIconChoice(
      'fish',
      'Fish dishes',
      Icons.set_meal_rounded,
      keywords: 'fish මාළු',
    ),
    CategoryIconChoice(
      'prawns',
      'Prawn dishes',
      Icons.set_meal_rounded,
      keywords: 'shrimp prawn ඉස්සෝ',
    ),
    CategoryIconChoice(
      'beef',
      'Beef dishes',
      Icons.restaurant_rounded,
      keywords: 'beef meat හරක්',
    ),
    CategoryIconChoice(
      'pork',
      'Pork dishes',
      Icons.restaurant_rounded,
      keywords: 'pork meat ඌරු',
    ),
    CategoryIconChoice(
      'soup',
      'Soup',
      Icons.soup_kitchen_rounded,
      keywords: 'soup සුප්',
    ),
    CategoryIconChoice(
      'salad',
      'Salads',
      Icons.eco_rounded,
      keywords: 'vegetable කොළ සලාද',
    ),
    CategoryIconChoice(
      'burger',
      'Burgers',
      Icons.lunch_dining_rounded,
      group: 'Bakery & snacks',
    ),
    CategoryIconChoice(
      'pizza',
      'Pizza',
      Icons.local_pizza_rounded,
      group: 'Bakery & snacks',
    ),
    CategoryIconChoice(
      'bakery',
      'Bakery',
      Icons.bakery_dining_rounded,
      group: 'Bakery & snacks',
    ),
    CategoryIconChoice(
      'breakfast',
      'Breakfast',
      Icons.breakfast_dining_rounded,
    ),
    CategoryIconChoice(
      'snacks',
      'Snacks',
      Icons.fastfood_rounded,
      group: 'Bakery & snacks',
    ),
    CategoryIconChoice(
      'sandwich',
      'Sandwiches',
      Icons.lunch_dining_outlined,
      group: 'Bakery & snacks',
    ),
    CategoryIconChoice(
      'rolls',
      'Rolls & patties',
      Icons.bakery_dining_outlined,
      group: 'Bakery & snacks',
    ),
    CategoryIconChoice(
      'fries',
      'Fries & sides',
      Icons.tapas_rounded,
      group: 'Bakery & snacks',
    ),
    CategoryIconChoice(
      'drink',
      'Drinks',
      Icons.local_drink_rounded,
      group: 'Drinks',
    ),
    CategoryIconChoice(
      'water',
      'Water',
      Icons.water_drop_rounded,
      group: 'Drinks',
    ),
    CategoryIconChoice(
      'coffee',
      'Coffee',
      Icons.coffee_rounded,
      group: 'Drinks',
    ),
    CategoryIconChoice(
      'tea',
      'Tea',
      Icons.emoji_food_beverage_rounded,
      group: 'Drinks',
    ),
    CategoryIconChoice(
      'juice',
      'Fresh juice',
      Icons.local_bar_rounded,
      group: 'Drinks',
      keywords: 'fruit lime දෙහි ජූස්',
    ),
    CategoryIconChoice(
      'soft_drinks',
      'Soft drinks',
      Icons.local_drink_outlined,
      group: 'Drinks',
      keywords: 'cola soda බීම',
    ),
    CategoryIconChoice(
      'milkshake',
      'Milkshakes',
      Icons.blender_rounded,
      group: 'Drinks',
    ),
    CategoryIconChoice(
      'iced_coffee',
      'Iced coffee',
      Icons.coffee_maker_rounded,
      group: 'Drinks',
    ),
    CategoryIconChoice(
      'milk',
      'Milk',
      Icons.local_cafe_rounded,
      group: 'Drinks',
      keywords: 'කිරි',
    ),
    CategoryIconChoice(
      'dessert',
      'Desserts',
      Icons.cake_rounded,
      group: 'Sweets',
    ),
    CategoryIconChoice(
      'icecream',
      'Ice cream',
      Icons.icecream_rounded,
      group: 'Sweets',
    ),
    CategoryIconChoice(
      'pudding',
      'Pudding / watalappan',
      Icons.icecream_outlined,
      group: 'Sweets',
    ),
    CategoryIconChoice(
      'cookies',
      'Cookies',
      Icons.cookie_rounded,
      group: 'Sweets',
    ),
    CategoryIconChoice(
      'sweets',
      'Sweet treats',
      Icons.cake_outlined,
      group: 'Sweets',
    ),
    CategoryIconChoice('seafood', 'Seafood', Icons.set_meal_rounded),
    CategoryIconChoice('grill', 'Grill', Icons.outdoor_grill_rounded),
    CategoryIconChoice('bbq', 'BBQ / skewers', Icons.kebab_dining_rounded),
    CategoryIconChoice('fruit', 'Fruit', Icons.apple_rounded),
    CategoryIconChoice(
      'grocery',
      'Grocery',
      Icons.shopping_basket_rounded,
      group: 'Other',
    ),
    CategoryIconChoice(
      'cigarettes',
      'Cigarettes',
      Icons.smoking_rooms_rounded,
      group: 'Other',
    ),
    CategoryIconChoice(
      'other',
      'Other items',
      Icons.inventory_2_rounded,
      group: 'Other',
    ),
  ];
  static CategoryIconChoice resolve(String? key) => choices.firstWhere(
    (choice) => choice.key == key,
    orElse: () => choices.first,
  );
}
