import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../design_system/components/error_state.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/money/money.dart';
import '../../../../design_system/clay/clay_card.dart';
import '../../../../design_system/components/loading_skeleton.dart';
import '../../../../design_system/components/money_text.dart';
import '../../../../design_system/components/progress_ring.dart';
import '../../../budgets/data/budget_repository.dart';
import '../../../budgets/domain/budget_calculations.dart';
import '../../../budgets/presentation/budget_ui.dart';
import '../../../categories/data/category_repository.dart';
import '../../../savings_goals/data/goal_repository.dart';
import '../../../savings_goals/presentation/goals_screen.dart';
import '../../../settings/application/privacy_controller.dart';

/// Budgets closest to their limit, highest usage first.
class BudgetProgressCard extends ConsumerWidget {
  const BudgetProgressCard({super.key, required this.compact});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final async = ref.watch(budgetProgressProvider);
    final th = ref.watch(budgetThresholdsProvider);
    final hidden = ref.watch(hideBalancesProvider);
    final cats = {
      for (final c in ref.watch(allCategoriesProvider).value ?? <Category>[])
        c.id: c,
    };
    return ClayCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Budgets', style: t.titleMedium)),
              TextButton(
                onPressed: () => context.go(RouteNames.budgets),
                child: const Text('See all'),
              ),
            ],
          ),
          async.when(
            loading: () => const LoadingSkeleton(height: 90),
            error: (_, _) => ErrorState(
              compact: true,
              what: 'budgets',
              onRetry: () => ref.invalidate(budgetProgressProvider),
            ),
            data: (list) {
              if (list.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: TextButton(
                    onPressed: () => context.push('/budgets/new'),
                    child: const Text('Create your first budget'),
                  ),
                );
              }
              final top = [...list]..sort((a, b) => b.ratio.compareTo(a.ratio));
              return Column(
                children: [
                  for (final b in top.take(compact ? 2 : 3))
                    InkWell(
                      onTap: () => context.push('/budgets/${b.plan.id}'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            ProgressRing(
                              value: b.ratio,
                              size: 44,
                              stroke: 6,
                              color: statusColor(
                                statusFor(b.spent, b.plan.limitMinor, th),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    budgetTitle(b.plan, cats),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    '${(b.ratio * 100).round()}% used',
                                    style: t.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            MoneyText(
                              Money(
                                b.remaining,
                                Currency.byCode(b.plan.currencyCode),
                              ),
                              hidden: hidden,
                              style: t.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Active goals with progress and deadlines.
class GoalsProgressCard extends ConsumerWidget {
  const GoalsProgressCard({super.key, required this.compact});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final async = ref.watch(goalsProvider);
    final hidden = ref.watch(hideBalancesProvider);
    return ClayCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Savings goals', style: t.titleMedium)),
              TextButton(
                onPressed: () => context.go(RouteNames.goals),
                child: const Text('See all'),
              ),
            ],
          ),
          async.when(
            loading: () => const LoadingSkeleton(height: 90),
            error: (_, _) => ErrorState(
              compact: true,
              what: 'goals',
              onRetry: () => ref.invalidate(goalsProvider),
            ),
            data: (goals) {
              if (goals.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: TextButton(
                    onPressed: () => context.push('/goals/new'),
                    child: const Text('Create your first goal'),
                  ),
                );
              }
              return Column(
                children: [
                  for (final g in goals.take(compact ? 2 : 3))
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: GoalCard(g: g, hidden: hidden, compact: true),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
