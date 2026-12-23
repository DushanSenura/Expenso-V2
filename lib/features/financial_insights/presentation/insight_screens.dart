import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design_system/components/error_state.dart';
import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/database/app_database.dart';
import '../../../core/money/money.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../../design_system/components/empty_state.dart';
import '../../../design_system/components/progress_ring.dart';
import '../../analytics/application/analytics_providers.dart';
import '../../categories/data/category_repository.dart';
import '../../profile/data/primary_currency.dart';
import '../../reports/presentation/report_widgets.dart';
import '../../settings/application/privacy_controller.dart';
import '../application/weekly_review_provider.dart';
import '../domain/financial_health.dart';
import '../domain/insights_engine.dart';
import '../../../design_system/components/brand_loader.dart';

Color insightColor(InsightSeverity s) => switch (s) {
  InsightSeverity.alert => AppColors.error,
  InsightSeverity.warning => AppColors.warning,
  InsightSeverity.info => AppColors.cyan,
  InsightSeverity.positive => AppColors.success,
};

IconData insightIcon(InsightSeverity s) => switch (s) {
  InsightSeverity.alert => Icons.error_outline,
  InsightSeverity.warning => Icons.warning_amber_rounded,
  InsightSeverity.info => Icons.info_outline,
  InsightSeverity.positive => Icons.check_circle_outline,
};

class InsightTile extends StatelessWidget {
  const InsightTile(this.insight, {super.key});
  final Insight insight;
  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: Icon(
        insightIcon(insight.severity),
        color: insightColor(insight.severity),
      ),
      title: Text(insight.title),
      subtitle: Text(insight.body),
      onTap: insight.route == null ? null : () => context.push(insight.route!),
    ),
  );
}

class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(insightsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Insights')),
      body: async.when(
        loading: () => const Center(child: BrandLoader()),
        error: (_, _) => ErrorState(
          what: 'insights',
          onRetry: () => ref.invalidate(insightsProvider),
        ),
        data: (list) => list.isEmpty
            ? const EmptyState(
                icon: Icons.lightbulb_outline,
                title: 'Nothing to flag',
                message:
                    'Insights appear as you add transactions, budgets and goals.',
              )
            : ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  for (final i in list) InsightTile(i),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'Insights are simple rules applied to your own data on this device. '
                    'They are not financial advice.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
      ),
    );
  }
}

class FinancialHealthScreen extends ConsumerWidget {
  const FinancialHealthScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(healthProvider);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Financial health')),
      body: async.when(
        loading: () => const Center(child: BrandLoader()),
        error: (_, _) => ErrorState(
          what: 'your financial health score',
          onRetry: () => ref.invalidate(healthProvider),
        ),
        data: (h) {
          final total = h.total;
          final color = total == null
              ? Theme.of(context).disabledColor
              : total >= 80
              ? AppColors.success
              : total >= 60
              ? AppColors.cyan
              : total >= 40
              ? AppColors.warning
              : AppColors.error;
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              ClayCard(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Row(
                  children: [
                    ProgressRing(
                      value: (total ?? 0) / 100,
                      color: color,
                      size: 110,
                      stroke: 12,
                      child: Text(
                        total?.toString() ?? '–',
                        style: t.headlineMedium,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xl),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            h.label,
                            style: t.titleMedium?.copyWith(color: color),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'A simple 0–100 summary of five habits, based on your last 90 days.',
                            style: t.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text('What makes up the score', style: t.titleMedium),
              for (final c in h.components)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${c.name} · ${(c.weight * 100).round()}%',
                            ),
                          ),
                          Text(c.score?.toString() ?? 'n/a'),
                        ],
                      ),
                      const SizedBox(height: 4),
                      LinearProgressIndicator(
                        value: (c.score ?? 0) / 100,
                        minHeight: 6,
                      ),
                      const SizedBox(height: 4),
                      Text(c.explanation, style: t.bodySmall),
                    ],
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              ExpansionTile(
                title: const Text('How it is calculated'),
                childrenPadding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  for (final line in healthMethodology.values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(line, style: t.bodySmall),
                    ),
                  Text(
                    'Components without enough data are left out and the others are re-weighted. '
                    'Savings accounts, investment accounts and fixed deposits make up the savings pool.',
                    style: t.bodySmall,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'This is an educational indicator, not a credit score and not professional financial advice.',
                style: t.bodySmall,
              ),
            ],
          );
        },
      ),
    );
  }
}

class CashForecastScreen extends ConsumerStatefulWidget {
  const CashForecastScreen({super.key});
  @override
  ConsumerState<CashForecastScreen> createState() => _CashForecastState();
}

class _CashForecastState extends ConsumerState<CashForecastScreen> {
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final cur = ref.watch(primaryCurrencyProvider);
    final hidden = ref.watch(hideBalancesProvider);
    final async = ref.watch(forecastProvider(_days));
    final t = Theme.of(context).textTheme;
    String fmt(int m) => hidden ? '••••' : Money(m, cur).format();
    return Scaffold(
      appBar: AppBar(title: const Text('Cash-flow forecast')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 7, label: Text('7 days')),
              ButtonSegment(value: 30, label: Text('30 days')),
              ButtonSegment(value: 90, label: Text('90 days')),
            ],
            selected: {_days},
            onSelectionChanged: (s) => setState(() => _days = s.first),
          ),
          const SizedBox(height: AppSpacing.lg),
          async.when(
            loading: () => const Center(child: BrandLoader()),
            error: (_, _) => ErrorState(
              compact: true,
              what: 'the forecast',
              onRetry: () => ref.invalidate(forecastProvider(_days)),
            ),
            data: (f) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClayCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      KeyValueRow('Balance today (actual)', fmt(f.opening)),
                      KeyValueRow('Expected income (forecast)', fmt(f.income)),
                      KeyValueRow(
                        'Expected expenses (forecast)',
                        fmt(f.expenses),
                      ),
                      const Divider(),
                      KeyValueRow(
                        'Estimated balance in $_days days',
                        fmt(f.closing),
                      ),
                      KeyValueRow('Lowest point', fmt(f.lowest)),
                      if (f.lowest < 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            'Your balance may dip below zero. Review upcoming payments.',
                            style: t.bodySmall?.copyWith(
                              color: AppColors.error,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Projected balance (dashed = forecast)',
                  style: t.titleMedium,
                ),
                MoneyLineChart(
                  values: [for (final d in f.daily) d.balance],
                  labels: [
                    for (final d in f.daily)
                      AppDates.numericMonthDay().format(d.day),
                  ],
                  currency: cur,
                  hidden: hidden,
                  dashed: true,
                  color: f.closing >= f.opening
                      ? AppColors.cyan
                      : AppColors.warning,
                ),
                const SizedBox(height: AppSpacing.md),
                Text('Scheduled items', style: t.titleMedium),
                if (f.items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Text(
                      'Nothing is scheduled in this period.',
                      style: t.bodySmall,
                    ),
                  ),
                for (final i in f.items)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(i.label),
                    subtitle: Text(
                      '${i.source} · ${AppDates.monthDay().format(i.date)}',
                    ),
                    trailing: Text(
                      '${i.amountMinor >= 0 ? '+' : '-'}${fmt(i.amountMinor.abs())}',
                      style: TextStyle(
                        color: i.amountMinor >= 0
                            ? AppColors.income
                            : AppColors.expense,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Based only on recurring income, bills and subscriptions already set up, starting from '
                  'your everyday cash and savings accounts. It does not predict day-to-day spending, so '
                  'real balances will usually be lower. Overdue bills are assumed paid today.',
                  style: t.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class WeeklyReviewScreen extends ConsumerStatefulWidget {
  const WeeklyReviewScreen({super.key});
  @override
  ConsumerState<WeeklyReviewScreen> createState() => _WeeklyReviewState();
}

class _WeeklyReviewState extends ConsumerState<WeeklyReviewScreen> {
  DateTime _day = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final cur = ref.watch(primaryCurrencyProvider);
    final hidden = ref.watch(hideBalancesProvider);
    final cats = {
      for (final c in ref.watch(allCategoriesProvider).value ?? <Category>[])
        c.id: c,
    };
    final async = ref.watch(
      weeklyReviewProvider(DateTime(_day.year, _day.month, _day.day)),
    );
    final t = Theme.of(context).textTheme;
    String fmt(int m) => hidden ? '••••' : Money(m, cur).format();
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('Weekly review')),
      body: async.when(
        loading: () => const Center(child: BrandLoader()),
        error: (_, _) => ErrorState(
          what: 'this review',
          onRetry: () => ref.invalidate(
            weeklyReviewProvider(DateTime(_day.year, _day.month, _day.day)),
          ),
        ),
        data: (r) {
          final df = AppDates.monthDay();
          final isCurrent =
              !now.isBefore(r.window.from) && !now.isAfter(r.window.to);
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Previous week',
                    icon: const Icon(Icons.chevron_left),
                    onPressed: () => setState(
                      () => _day = r.window.from.subtract(
                        const Duration(days: 1),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        '${df.format(r.window.from)} – ${df.format(r.window.to)}${isCurrent ? ' (this week)' : ''}',
                        style: t.titleMedium,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next week',
                    icon: const Icon(Icons.chevron_right),
                    onPressed: isCurrent
                        ? null
                        : () => setState(
                            () =>
                                _day = r.window.to.add(const Duration(days: 1)),
                          ),
                  ),
                ],
              ),
              ClayCard(
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: LabeledValue(
                            'Income',
                            fmt(r.income),
                            color: AppColors.income,
                          ),
                        ),
                        Expanded(
                          child: LabeledValue(
                            'Expenses',
                            fmt(r.expense),
                            color: AppColors.expense,
                          ),
                        ),
                        Expanded(
                          child: LabeledValue(
                            'Net',
                            fmt(r.net),
                            color: r.net >= 0
                                ? AppColors.income
                                : AppColors.expense,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              ClayCard(
                child: Column(
                  children: [
                    KeyValueRow(
                      'Top spending category',
                      r.topCategoryId == null
                          ? 'None'
                          : '${cats[r.topCategoryId]?.name ?? 'Category'} · ${fmt(r.topCategoryAmount)}',
                    ),
                    KeyValueRow(
                      'Budgets',
                      r.budgetsOk + r.budgetsWarn == 0
                          ? 'No budgets'
                          : '${r.budgetsOk} on track · ${r.budgetsWarn} need attention',
                    ),
                    KeyValueRow('Added to savings goals', fmt(r.savedToGoals)),
                    if (isCurrent)
                      KeyValueRow(
                        'Payments in the next 7 days',
                        r.upcomingCount == 0
                            ? 'None'
                            : '${r.upcomingCount} · ${fmt(r.upcomingTotal)}',
                      ),
                  ],
                ),
              ),
              if (r.insight != null) ...[
                const SizedBox(height: AppSpacing.lg),
                Text('Worth a look', style: t.titleMedium),
                InsightTile(r.insight!),
              ],
              const SizedBox(height: AppSpacing.md),
              Text(
                'Reviews are rebuilt from your records, so you can open any past week. '
                'Budget status is shown as of the end of that week.',
                style: t.bodySmall,
              ),
            ],
          );
        },
      ),
    );
  }
}
