import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design_system/components/error_state.dart';
import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/database/app_database.dart';
import '../../../core/money/money.dart';
import '../../../design_system/components/category_icon.dart';
import '../../../design_system/components/empty_state.dart';
import '../../../design_system/components/loading_skeleton.dart';
import '../../../design_system/components/progress_ring.dart';
import '../../analytics/application/analytics_providers.dart';
import '../../budgets/data/budget_repository.dart';
import '../../budgets/domain/budget_calculations.dart';
import '../../budgets/presentation/budget_ui.dart';
import '../../categories/data/category_repository.dart';
import '../../dashboard/domain/dashboard_calculations.dart';
import '../../settings/application/privacy_controller.dart';
import 'report_widgets.dart';

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  Future<void> _custom(BuildContext context, WidgetRef ref) async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1),
    );
    if (r != null) ref.read(reportSelectionProvider.notifier).custom(r);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sel = ref.watch(reportSelectionProvider);
    final data = ref.watch(reportDataProvider);
    final w = ref.watch(reportWindowsProvider).window;
    final df = AppDates.monthDay();
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Reports'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Overview'),
              Tab(text: 'Spending'),
              Tab(text: 'Net worth'),
            ],
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                0,
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final r in ReportRange.values)
                      Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.sm),
                        child: ChoiceChip(
                          label: Text(r.label),
                          selected: sel.range == r,
                          onSelected: (_) => r == ReportRange.custom
                              ? _custom(context, ref)
                              : ref
                                    .read(reportSelectionProvider.notifier)
                                    .preset(r),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: 4,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${df.format(w.from)} – ${df.format(w.to)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
            Expanded(
              child: data.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(AppSpacing.lg),
                  child: LoadingSkeleton(height: 200),
                ),
                error: (_, _) => ErrorState(
                  what: 'the report',
                  onRetry: () => ref.invalidate(reportDataProvider),
                ),
                data: (d) => TabBarView(
                  children: [
                    _Overview(d: d),
                    _Spending(d: d),
                    _NetWorth(d: d),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

EdgeInsets get _pad =>
    const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 100);

class _Overview extends ConsumerWidget {
  const _Overview({required this.d});
  final ReportData d;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(hideBalancesProvider);
    final th = ref.watch(budgetThresholdsProvider);
    final cats = {
      for (final c in ref.watch(allCategoriesProvider).value ?? <Category>[])
        c.id: c,
    };
    final cur = d.currency;
    String fmt(int m) => hidden ? '••••' : Money(m, cur).format();
    final s = d.summary;
    final prev = d.previousSummary;
    final t = Theme.of(context).textTheme;
    return ListView(
      padding: _pad,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          children: [
            ActionChip(
              avatar: const Icon(Icons.favorite_outline, size: 18),
              label: const Text('Financial health'),
              onPressed: () => context.push('/reports/health'),
            ),
            ActionChip(
              avatar: const Icon(Icons.lightbulb_outline, size: 18),
              label: const Text('Insights'),
              onPressed: () => context.push('/reports/insights'),
            ),
            ActionChip(
              avatar: const Icon(Icons.timeline, size: 18),
              label: const Text('Cash-flow forecast'),
              onPressed: () => context.push('/reports/forecast'),
            ),
            ActionChip(
              avatar: const Icon(Icons.event_note_outlined, size: 18),
              label: const Text('Weekly review'),
              onPressed: () => context.push('/reports/weekly'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        ReportSection(
          title: 'Cash flow',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: LabeledValue(
                      'Income',
                      fmt(s.income),
                      color: AppColors.income,
                    ),
                  ),
                  Expanded(
                    child: LabeledValue(
                      'Expenses',
                      fmt(s.expense),
                      color: AppColors.expense,
                    ),
                  ),
                  Expanded(
                    child: LabeledValue(
                      'Net',
                      fmt(s.net),
                      color: s.net >= 0 ? AppColors.income : AppColors.expense,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              KeyValueRow(
                'Savings rate',
                s.savingsRate == null
                    ? 'No income in this period'
                    : '${(s.savingsRate! * 100).round()}%',
              ),
              KeyValueRow('Average daily spending', fmt(s.avgDailySpend)),
              KeyValueRow('Transactions', '${s.count}'),
              const SizedBox(height: AppSpacing.sm),
              TrendLabel(
                change: percentChange(s.expense, prev.expense),
                upIsGood: false,
                suffix: 'spending vs previous period',
              ),
              TrendLabel(
                change: percentChange(s.income, prev.income),
                suffix: 'income vs previous period',
              ),
            ],
          ),
        ),
        ReportSection(
          title: 'Last 6 months',
          child: d.trend.every((p) => p.income == 0 && p.expense == 0)
              ? Text('No data yet.', style: t.bodySmall)
              : SizedBox(
                  height: 190,
                  child: BarChart(
                    BarChartData(
                      borderData: FlBorderData(show: false),
                      gridData: const FlGridData(drawVerticalLine: false),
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
                                shortMonth(d.trend[v.toInt()].month),
                                style: const TextStyle(fontSize: 10),
                              ),
                            ),
                          ),
                        ),
                      ),
                      barTouchData: BarTouchData(
                        touchTooltipData: BarTouchTooltipData(
                          getTooltipItem: (g, gi, rod, ri) {
                            final p = d.trend[g.x];
                            return BarTooltipItem(
                              '${shortMonth(p.month)}\n${ri == 0 ? 'Income' : 'Expenses'}: ${fmt(ri == 0 ? p.income : p.expense)}',
                              const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            );
                          },
                        ),
                      ),
                      barGroups: [
                        for (var i = 0; i < d.trend.length; i++)
                          BarChartGroupData(
                            x: i,
                            barsSpace: 2,
                            barRods: [
                              BarChartRodData(
                                toY: d.trend[i].income / cur.factor,
                                width: 9,
                                color: AppColors.income,
                                borderRadius: BorderRadius.circular(2),
                              ),
                              BarChartRodData(
                                toY: d.trend[i].expense / cur.factor,
                                width: 9,
                                color: AppColors.expense,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
        ),
        ReportSection(
          title: 'Budget performance',
          child: d.budgets.isEmpty
              ? Text('No budgets yet.', style: t.bodySmall)
              : Column(
                  children: [
                    for (final b in d.budgets)
                      InkWell(
                        onTap: () => context.push('/budgets/${b.plan.id}'),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              ProgressRing(
                                value: b.ratio,
                                size: 40,
                                stroke: 6,
                                color: statusColor(
                                  statusFor(b.spent, b.plan.limitMinor, th),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Text(
                                  budgetTitle(b.plan, cats),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text('${(b.ratio * 100).round()}%'),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
        ),
        ReportSection(
          title: 'Accounts',
          child: Column(
            children: [
              if (d.accounts.isEmpty) Text('No accounts.', style: t.bodySmall),
              for (final a in d.accounts)
                KeyValueRow(
                  a.account.name,
                  hidden ? '••••' : a.balance.format(),
                ),
              const Divider(),
              KeyValueRow('Assets', fmt(d.netWorthNow.assets)),
              KeyValueRow('Liabilities', fmt(d.netWorthNow.liabilities)),
              KeyValueRow('Net worth', fmt(d.netWorthNow.net)),
            ],
          ),
        ),
        ReportSection(
          title: 'Recurring costs',
          child: Column(
            children: [
              KeyValueRow(
                'Subscriptions per month',
                fmt(d.subscriptionsMonthly),
              ),
              KeyValueRow('Subscriptions per year', fmt(d.subscriptionsAnnual)),
              KeyValueRow(
                'Recurring expense rules per month',
                fmt(d.recurringExpenseMonthly),
              ),
            ],
          ),
        ),
        ReportSection(
          title: 'Savings goals',
          child: d.goals.where((g) => !g.goal.isArchived).isEmpty
              ? Text('No goals yet.', style: t.bodySmall)
              : Column(
                  children: [
                    for (final g in d.goals.where((g) => !g.goal.isArchived))
                      KeyValueRow(
                        g.goal.name,
                        '${(g.ratio * 100).round()}% · ${hidden ? '••••' : g.saved.format()}',
                      ),
                  ],
                ),
        ),
        ReportSection(
          title: 'Fixed deposits',
          child: Column(
            children: [
              KeyValueRow('Active principal', fmt(d.fdPrincipal)),
              KeyValueRow('Estimated at maturity', fmt(d.fdEstimatedMaturity)),
            ],
          ),
        ),
      ],
    );
  }
}

class _Spending extends ConsumerWidget {
  const _Spending({required this.d});
  final ReportData d;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(hideBalancesProvider);
    final cats = {
      for (final c in ref.watch(allCategoriesProvider).value ?? <Category>[])
        c.id: c,
    };
    final parentOf = ref.watch(categoryTreeProvider).parentOf;
    final cur = d.currency;
    String fmt(int m) => hidden ? '••••' : Money(m, cur).format();
    final t = Theme.of(context).textTheme;
    final total = d.spending.fold<int>(0, (a, s) => a + s.amountMinor);
    if (d.spending.isEmpty && d.merchants.isEmpty) {
      return const EmptyState(
        icon: Icons.pie_chart_outline,
        title: 'No spending',
        message: 'Nothing was spent in this period.',
      );
    }
    Color colorOf(String id) => Color(cats[id]?.colorValue ?? 0xFF94A3B8);
    return ListView(
      padding: _pad,
      children: [
        ReportSection(
          title: 'By category',
          child: Column(
            children: [
              SizedBox(
                height: 180,
                child: PieChart(
                  PieChartData(
                    centerSpaceRadius: 48,
                    sectionsSpace: 2,
                    sections: [
                      for (final s in d.spending)
                        PieChartSectionData(
                          value: s.amountMinor.toDouble(),
                          color: colorOf(s.categoryId),
                          title: '',
                          radius: 26,
                        ),
                    ],
                  ),
                ),
              ),
              for (final s in d.spending) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      CategoryIcon(
                        iconKey: cats[s.categoryId]?.iconKey ?? 'other',
                        color: colorOf(s.categoryId),
                        size: 30,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Text(
                          cats[s.categoryId]?.name ?? 'Category',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(fmt(s.amountMinor)),
                        ),
                      ),
                      SizedBox(
                        width: 46,
                        child: Text(
                          '${(s.amountMinor * 100 / total).round()}%',
                          textAlign: TextAlign.end,
                          style: t.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
                // Subcategory breakdown under its parent.
                for (final sub in d.spendingDetail.where(
                  (x) => parentOf[x.categoryId] == s.categoryId,
                ))
                  Padding(
                    padding: const EdgeInsets.only(left: 42, top: 2, bottom: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            cats[sub.categoryId]?.name ?? 'Subcategory',
                            overflow: TextOverflow.ellipsis,
                            style: t.bodySmall,
                          ),
                        ),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              fmt(sub.amountMinor),
                              style: t.bodySmall,
                            ),
                          ),
                        ),
                        const SizedBox(width: 46),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
        ReportSection(
          title: 'Change vs previous period',
          child: d.spendingChanges.isEmpty
              ? Text('Nothing to compare.', style: t.bodySmall)
              : Column(
                  children: [
                    for (final c in d.spendingChanges.take(6))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                cats[c.categoryId]?.name ?? 'Category',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '${c.delta >= 0 ? '+' : '-'}${fmt(c.delta.abs())}',
                                  style: TextStyle(
                                    color: c.delta > 0
                                        ? AppColors.expense
                                        : AppColors.income,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 60,
                              child: Text(
                                c.change == null
                                    ? 'new'
                                    : '${(c.change! * 100).round()}%',
                                textAlign: TextAlign.end,
                                style: t.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        ReportSection(
          title: 'Top merchants',
          child: d.merchants.isEmpty
              ? Text(
                  'Add a merchant to transactions to see this.',
                  style: t.bodySmall,
                )
              : Column(
                  children: [
                    for (final m in d.merchants)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                m.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text('${m.count}×', style: t.bodySmall),
                            const SizedBox(width: AppSpacing.md),
                            Text(fmt(m.total)),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        ReportSection(
          title: 'Weekdays vs weekends',
          child: Column(
            children: [
              KeyValueRow('Weekday average per day', fmt(d.weekday.weekdayAvg)),
              KeyValueRow('Weekend average per day', fmt(d.weekday.weekendAvg)),
              KeyValueRow(
                'Average daily spending',
                fmt(d.summary.avgDailySpend),
              ),
            ],
          ),
        ),
        ReportSection(
          title: 'Spending spikes',
          child: d.spikes.isEmpty
              ? Text('No unusual days in this period.', style: t.bodySmall)
              : Column(
                  children: [
                    for (final s in d.spikes.take(5))
                      KeyValueRow(
                        AppDates.weekdayMonthDay().format(s.day),
                        '${fmt(s.amount)} (usually ${fmt(s.average)})',
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _NetWorth extends ConsumerWidget {
  const _NetWorth({required this.d});
  final ReportData d;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(hideBalancesProvider);
    final cur = d.currency;
    String fmt(int m) => hidden ? '••••' : Money(m, cur).format();
    final t = Theme.of(context).textTheme;
    final h = d.netWorthHistory;
    final change = h.length >= 2 ? h.last.net - h[h.length - 2].net : null;
    return ListView(
      padding: _pad,
      children: [
        ReportSection(
          title: 'Net worth today',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                fmt(d.netWorthNow.net),
                style: t.displayLarge?.copyWith(fontSize: 32),
              ),
              if (change != null)
                Text(
                  '${change >= 0 ? '+' : '-'}${fmt(change.abs())} since last month-end',
                  style: t.bodySmall?.copyWith(
                    color: change >= 0 ? AppColors.income : AppColors.expense,
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              KeyValueRow('Assets', fmt(d.netWorthNow.assets)),
              KeyValueRow('Liabilities', fmt(d.netWorthNow.liabilities)),
            ],
          ),
        ),
        ReportSection(
          title: 'History',
          child: MoneyLineChart(
            values: [for (final p in h) p.net],
            labels: [for (final p in h) shortMonth(p.date)],
            currency: cur,
            hidden: hidden,
          ),
        ),
        Text(
          'Includes accounts marked “include in totals” in ${cur.code}, and fixed deposits at '
          'principal. Savings-goal money stays inside its account, so it is not counted twice.',
          style: t.bodySmall,
        ),
      ],
    );
  }
}
