import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design_system/components/error_state.dart';
import '../../../core/utils/app_dates.dart';
import '../../../app/router/route_names.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/database/app_database.dart';
import '../../../core/money/money.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../../design_system/components/money_text.dart';
import '../../../design_system/components/progress_ring.dart';
import '../../categories/data/category_repository.dart';
import '../../settings/application/privacy_controller.dart';
import '../../transactions/application/transaction_list_controller.dart';
import '../../transactions/domain/transaction_input.dart';
import '../data/budget_repository.dart';
import '../domain/budget_calculations.dart';
import 'budget_ui.dart';
import '../../../design_system/components/brand_loader.dart';

class BudgetDetailScreen extends ConsumerWidget {
  const BudgetDetailScreen({super.key, required this.budgetId});
  final String budgetId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(budgetProgressProvider).value;
    final plan = ref.watch(budgetPlanProvider(budgetId)).value;
    final p = progress?.where((b) => b.plan.id == budgetId).firstOrNull;
    final cats = {
      for (final c in ref.watch(allCategoriesProvider).value ?? <Category>[])
        c.id: c,
    };
    if (plan == null || p == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: plan != null && plan.isArchived
              ? const Text('This budget is archived.')
              : const BrandLoader(),
        ),
      );
    }
    final th = ref.watch(budgetThresholdsProvider);
    final hidden = ref.watch(hideBalancesProvider);
    final t = Theme.of(context).textTheme;
    final cur = Currency.byCode(plan.currencyCode);
    final status = statusFor(p.spent, plan.limitMinor, th);
    final now = DateTime.now();
    final forecast = forecastFor(
      period: p.period,
      spent: p.spent,
      limit: plan.limitMinor,
      window: p.window,
      now: now,
    );
    final allowance = dailyAllowance(
      spent: p.spent,
      limit: plan.limitMinor,
      window: p.window,
      now: now,
    );
    String fmt(int minor) => hidden ? '••••' : Money(minor, cur).format();
    final df = AppDates.monthDay();

    return Scaffold(
      appBar: AppBar(
        title: Text(budgetTitle(plan, cats)),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.push('/budgets/$budgetId/edit'),
          ),
          IconButton(
            tooltip: 'Archive',
            icon: const Icon(Icons.archive_outlined),
            onPressed: () async {
              await ref
                  .read(budgetRepositoryProvider)
                  .setArchived(budgetId, true);
              if (context.mounted) context.pop();
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          ClayCard(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Row(
              children: [
                Hero(
                  tag: 'budget-${plan.id}',
                  child: ProgressRing(
                    semanticLabel: '${plan.name} budget',
                    value: p.ratio,
                    color: statusColor(status),
                    size: 110,
                    stroke: 12,
                    child: Text(
                      '${(p.ratio * 100).round()}%',
                      style: t.titleMedium,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xl),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        status.label,
                        style: t.titleMedium?.copyWith(
                          color: statusColor(status),
                        ),
                      ),
                      Text(
                        '${p.period.label} · ${df.format(p.window.from)} – ${df.format(p.window.to)}',
                        style: t.bodySmall,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text('Spent ${fmt(p.spent)}'),
                      Text('Limit ${fmt(plan.limitMinor)}'),
                      Text(
                        p.remaining >= 0
                            ? 'Remaining ${fmt(p.remaining)}'
                            : 'Over by ${fmt(-p.remaining)}',
                        style: TextStyle(
                          color: p.remaining >= 0 ? null : AppColors.error,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          ClayCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Outlook', style: t.titleMedium),
                const SizedBox(height: AppSpacing.sm),
                if (allowance > 0 && p.period != BudgetPeriod.daily)
                  Text(
                    'You can spend about ${fmt(allowance)} per day for the rest of this period.',
                  ),
                if (forecast != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'At your current pace, spending would reach about ${fmt(forecast.projectedMinor)} '
                    'by ${df.format(p.window.to)} '
                    '(${forecast.willExceed ? 'above' : 'within'} your limit).',
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'This is an estimate from spending so far, not a guarantee.',
                    style: t.bodySmall,
                  ),
                ] else
                  Text(
                    p.period == BudgetPeriod.daily
                        ? 'Forecasts are not shown for daily budgets.'
                        : 'Not enough activity yet to project spending.',
                    style: t.bodySmall,
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (plan.categoryId != null)
            OutlinedButton.icon(
              icon: const Icon(Icons.list_alt),
              label: const Text('View matching transactions'),
              onPressed: () {
                ref
                    .read(transactionFilterProvider.notifier)
                    .set(
                      TransactionFilter(
                        types: const {TxType.expense},
                        categoryIds: {plan.categoryId!},
                        from: p.window.from,
                        to: p.window.to,
                      ),
                    );
                context.go(RouteNames.transactions);
              },
            ),
          if (p.period != BudgetPeriod.custom) ...[
            const SizedBox(height: AppSpacing.lg),
            _History(plan: plan, cur: cur, hidden: hidden),
          ],
        ],
      ),
    );
  }
}

class _History extends ConsumerWidget {
  const _History({required this.plan, required this.cur, required this.hidden});
  final BudgetPlan plan;
  final Currency cur;
  final bool hidden;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final async = ref.watch(budgetHistoryProvider(plan));
    final df = AppDates.monthDay();
    return ClayCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('History', style: t.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          async.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: Center(child: BrandLoader()),
            ),
            error: (_, _) => ErrorState(
              compact: true,
              what: 'history',
              onRetry: () => ref.invalidate(budgetHistoryProvider(plan)),
            ),
            data: (rows) {
              if (rows.every((r) => r.spent == 0)) {
                return Text(
                  'No spending in earlier periods.',
                  style: t.bodySmall,
                );
              }
              final ordered = rows.reversed.toList(); // oldest first
              final div = math.pow(10, cur.decimals);
              final maxY =
                  math.max(
                    plan.limitMinor,
                    ordered.map((r) => r.spent).reduce(math.max),
                  ) /
                  div;
              return Column(
                children: [
                  SizedBox(
                    height: 150,
                    child: BarChart(
                      BarChartData(
                        maxY: maxY * 1.15,
                        gridData: const FlGridData(show: false),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          leftTitles: const AxisTitles(),
                          topTitles: const AxisTitles(),
                          rightTitles: const AxisTitles(),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 22,
                              getTitlesWidget: (v, meta) => SideTitleWidget(
                                meta: meta,
                                child: Text(
                                  df.format(ordered[v.toInt()].window.from),
                                  style: const TextStyle(fontSize: 10),
                                ),
                              ),
                            ),
                          ),
                        ),
                        extraLinesData: ExtraLinesData(
                          horizontalLines: [
                            HorizontalLine(
                              y: plan.limitMinor / div,
                              color: AppColors.warning,
                              strokeWidth: 1.5,
                              dashArray: [6, 4],
                            ),
                          ],
                        ),
                        barGroups: [
                          for (var i = 0; i < ordered.length; i++)
                            BarChartGroupData(
                              x: i,
                              barRods: [
                                BarChartRodData(
                                  toY: ordered[i].spent / div,
                                  width: 18,
                                  borderRadius: BorderRadius.circular(4),
                                  color: ordered[i].spent > plan.limitMinor
                                      ? AppColors.error
                                      : AppColors.cyan,
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  for (final r in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Text(
                            '${df.format(r.window.from)} – ${df.format(r.window.to)}',
                            style: t.bodySmall,
                          ),
                          const Spacer(),
                          MoneyText(Money(r.spent, cur), hidden: hidden),
                          const SizedBox(width: 8),
                          Icon(
                            r.spent > plan.limitMinor
                                ? Icons.close
                                : Icons.check,
                            size: 16,
                            color: r.spent > plan.limitMinor
                                ? AppColors.error
                                : AppColors.success,
                          ),
                        ],
                      ),
                    ),
                  Text('Dashed line is your limit.', style: t.bodySmall),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
