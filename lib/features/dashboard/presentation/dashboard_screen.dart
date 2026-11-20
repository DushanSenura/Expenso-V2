import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../design_system/clay/clay_button.dart';
import '../../../design_system/motion/staggered_list.dart';
import '../../accounts/data/account_repository.dart';
import '../../shell/presentation/quick_actions_sheet.dart';
import '../application/dashboard_providers.dart';
import '../domain/dashboard_layout.dart';
import 'widgets/accounts_carousel.dart';
import 'widgets/balance_card.dart';
import 'widgets/cash_flow_card.dart';
import 'widgets/dashboard_header.dart';
import 'widgets/insights_card.dart';
import 'widgets/planning_cards.dart';
import 'widgets/upcoming_card.dart';
import 'widgets/recent_transactions_card.dart';
import 'widgets/spending_card.dart';

/// Number of accounts, read from the real database.
final accountCountProvider = Provider<AsyncValue<int>>(
  (ref) => ref.watch(accountsProvider).whenData((l) => l.length),
);

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  Widget _section(String id, bool compact, BuildContext context) {
    switch (id) {
      case DashboardSection.balance:
        return BalanceCard(compact: compact);
      case DashboardSection.quickActions:
        return Row(
          children: [
            for (final (label, icon, color, type) in const [
              (
                'Expense',
                Icons.remove_circle_outline,
                AppColors.expense,
                'expense',
              ),
              ('Income', Icons.add_circle_outline, AppColors.income, 'income'),
              ('More', Icons.apps_rounded, AppColors.transfer, 'more'),
            ])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                  ),
                  child: ClayButton(
                    label: label,
                    icon: icon,
                    color: color,
                    onPressed: () => type == 'more'
                        ? showQuickActions(context, withoutEntries: true)
                        : context.push('/transactions/new?type=$type'),
                  ),
                ),
              ),
          ],
        );
      case DashboardSection.cashFlow:
        return CashFlowCard(compact: compact);
      case DashboardSection.spending:
        return SpendingCard(compact: compact);
      case DashboardSection.insights:
        return InsightsCard(compact: compact);
      case DashboardSection.upcoming:
        return UpcomingCard(compact: compact);
      case DashboardSection.budgets:
        return BudgetProgressCard(compact: compact);
      case DashboardSection.goals:
        return GoalsProgressCard(compact: compact);
      case DashboardSection.accounts:
        return AccountsCarousel(compact: compact);
      case DashboardSection.recent:
        return RecentTransactionsCard(compact: compact);
    }
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(dashboardLayoutProvider);
    final gap = layout.compact ? AppSpacing.md : AppSpacing.lg;
    final ids = layout.visibleIds;
    final width = MediaQuery.sizeOf(context).width;
    // Tablets and desktops: the sidebar takes ~80-250px, so judge the
    // dashboard's own room, not the window.
    final room = width - (width >= 1100 ? 250 : (width >= 720 ? 100 : 0));
    final twoColumns = room >= 860;

    Widget section(int i, String id) => StaggeredEntrance(
      key: ValueKey('section-$id'),
      index: i,
      child: _section(id, layout.compact, context),
    );

    final Widget sections;
    if (twoColumns) {
      // Alternate sections between two columns so both stay balanced.
      final left = <Widget>[];
      final right = <Widget>[];
      for (var i = 0; i < ids.length; i++) {
        (i.isEven ? left : right)
          ..add(section(i, ids[i]))
          ..add(SizedBox(height: gap));
      }
      sections = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Column(children: left)),
          SizedBox(width: gap),
          Expanded(child: Column(children: right)),
        ],
      );
    } else {
      sections = Column(
        children: [
          for (var i = 0; i < ids.length; i++) ...[
            section(i, ids[i]),
            SizedBox(height: gap),
          ],
        ],
      );
    }

    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: twoColumns ? 1200 : 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              120,
            ),
            children: [
              const DashboardHeader(),
              SizedBox(height: gap),
              sections,
              if (ids.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(AppSpacing.xl),
                  child: Center(child: Text('All sections are hidden.')),
                ),
              Center(
                child: TextButton.icon(
                  icon: const Icon(Icons.dashboard_customize_outlined),
                  label: const Text('Customize dashboard'),
                  onPressed: () => context.push('/dashboard/customize'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
