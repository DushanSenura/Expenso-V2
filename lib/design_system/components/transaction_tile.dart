import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_tokens.dart';
import '../../core/database/app_database.dart';
import '../../core/money/money.dart';
import 'category_icon.dart';

/// One row in a transaction list. Presentation only: callers resolve names.
class TransactionTile extends StatelessWidget {
  const TransactionTile({
    super.key,
    required this.tx,
    required this.title,
    required this.subtitle,
    this.category,
    this.onTap,
    this.hidden = false,
  });

  final Transaction tx;
  final String title;
  final String subtitle;
  final Category? category;
  final VoidCallback? onTap;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final money = Money(tx.amountMinor, Currency.byCode(tx.currencyCode));
    final (sign, color) = switch (tx.type) {
      'income' => ('+', AppColors.income),
      'expense' => ('-', AppColors.expense),
      _ => ('', AppColors.transfer),
    };
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 2,
      ),
      leading: tx.type == 'transfer'
          ? const CategoryIcon(
              color: AppColors.transfer,
              icon: Icons.swap_horiz,
            )
          : CategoryIcon(
              iconKey: category?.iconKey ?? 'other',
              color: Color(category?.colorValue ?? 0xFF94A3B8),
            ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        subtitle,
        style: t.bodySmall,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: ConstrainedBox(
        // Long amounts at large text sizes shrink instead of overflowing.
        constraints: const BoxConstraints(maxWidth: 140),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(
            hidden ? '••••' : '$sign${money.format()}',
            style: t.titleMedium?.copyWith(
              color: color,
              fontFeatures: AppTypography.tabular,
            ),
          ),
        ),
      ),
    );
  }
}
