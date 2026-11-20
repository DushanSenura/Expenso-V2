class DefaultCategory {
  const DefaultCategory(this.name, this.kind, this.color, this.icon);
  final String name;
  final String kind; // income | expense
  final int color;
  final String icon;
}

const defaultCategories = [
  DefaultCategory('Food & Dining', 'expense', 0xFFF97316, 'restaurant'),
  DefaultCategory('Groceries', 'expense', 0xFF22C55E, 'groceries'),
  DefaultCategory('Transport', 'expense', 0xFF3B82F6, 'transport'),
  DefaultCategory('Shopping', 'expense', 0xFFEC4899, 'shopping'),
  DefaultCategory('Bills & Utilities', 'expense', 0xFFEAB308, 'bills'),
  DefaultCategory('Housing', 'expense', 0xFF8B5CF6, 'home'),
  DefaultCategory('Health', 'expense', 0xFFEF4444, 'health'),
  DefaultCategory('Entertainment', 'expense', 0xFF06B6D4, 'entertainment'),
  DefaultCategory('Education', 'expense', 0xFF6366F1, 'education'),
  DefaultCategory('Travel', 'expense', 0xFF14B8A6, 'travel'),
  DefaultCategory('Other', 'expense', 0xFF94A3B8, 'other'),
  DefaultCategory('Salary', 'income', 0xFF10B981, 'salary'),
  DefaultCategory('Business', 'income', 0xFF0EA5E9, 'business'),
  DefaultCategory('Gifts', 'income', 0xFFF472B6, 'gift'),
  DefaultCategory('Interest', 'income', 0xFFA78BFA, 'interest'),
  DefaultCategory('Other income', 'income', 0xFF94A3B8, 'other'),
];
