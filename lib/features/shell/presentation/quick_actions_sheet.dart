import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../design_system/glass/glass_bottom_sheet.dart';

class _Action {
  const _Action(this.label, this.icon, this.route, this.color);
  final String label;
  final IconData icon;
  final String route;
  final Color color;
}

const _actions = [
  _Action(
    'Add expense',
    Icons.remove_circle_outline,
    '/transactions/new?type=expense',
    AppColors.expense,
  ),
  _Action(
    'Add income',
    Icons.add_circle_outline,
    '/transactions/new?type=income',
    AppColors.income,
  ),
  _Action(
    'Transfer money',
    Icons.swap_horiz,
    '/transactions/new?type=transfer',
    AppColors.transfer,
  ),
  _Action(
    'Add bill',
    Icons.receipt_long_outlined,
    '/bills/new',
    AppColors.warning,
  ),
  _Action(
    'Add subscription',
    Icons.subscriptions_outlined,
    '/subscriptions/new',
    AppColors.lavender,
  ),
  _Action(
    'New budget',
    Icons.pie_chart_outline,
    '/budgets/new',
    AppColors.cyan,
  ),
  _Action(
    'New savings goal',
    Icons.flag_outlined,
    '/goals/new',
    AppColors.mint,
  ),
];

/// The central "add something" menu, shown as a glass bottom sheet.
///
/// With [withoutEntries] the Expense and Income items are left out; the
/// dashboard uses that because it already shows those two buttons itself.
Future<void> showQuickActions(
  BuildContext context, {
  bool withoutEntries = false,
}) {
  final actions = withoutEntries ? _actions.skip(2) : _actions;
  return showGlassBottomSheet<void>(
    context: context,
    semanticLabel: 'Quick actions',
    builder: (sheet) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Quick actions', style: Theme.of(sheet).textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        for (final a in actions)
          ListTile(
            minTileHeight: 52,
            contentPadding: EdgeInsets.zero,
            leading: Icon(a.icon, color: a.color),
            title: Text(a.label),
            onTap: () {
              Navigator.pop(sheet);
              context.push(a.route);
            },
          ),
      ],
    ),
  );
}
