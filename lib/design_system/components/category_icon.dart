import 'package:flutter/material.dart';

const categoryIcons = <String, IconData>{
  'restaurant': Icons.restaurant,
  'groceries': Icons.shopping_basket,
  'transport': Icons.directions_bus,
  'shopping': Icons.shopping_bag,
  'bills': Icons.receipt,
  'home': Icons.home,
  'health': Icons.favorite,
  'entertainment': Icons.movie,
  'education': Icons.school,
  'travel': Icons.flight,
  'other': Icons.category,
  'salary': Icons.payments,
  'business': Icons.storefront,
  'gift': Icons.card_giftcard,
  'interest': Icons.trending_up,
  'pets': Icons.pets,
  'fitness': Icons.fitness_center,
  'phone': Icons.smartphone,
};

IconData categoryIconFor(String key) => categoryIcons[key] ?? Icons.category;

class CategoryIcon extends StatelessWidget {
  const CategoryIcon({
    super.key,
    this.iconKey = 'other',
    required this.color,
    this.size = 40,
    this.icon,
  });
  final String iconKey;
  final Color color;
  final double size;

  /// Overrides the icon looked up from [iconKey].
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha: 0.18),
      ),
      child: Icon(
        icon ?? categoryIconFor(iconKey),
        color: color,
        size: size * 0.5,
      ),
    );
  }
}
