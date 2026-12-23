import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../design_system/components/error_state.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../core/money/money.dart';
import '../../../../design_system/clay/clay_card.dart';
import '../../../../design_system/components/loading_skeleton.dart';
import '../../../../design_system/motion/chart_transitions.dart';
import '../../../../design_system/motion/motion_tokens.dart';
import '../../../profile/data/primary_currency.dart';
import '../../../settings/application/privacy_controller.dart';
import '../../application/dashboard_providers.dart';
import '../../domain/dashboard_calculations.dart';

class CashFlowCard extends ConsumerWidget {
  const CashFlowCard({super.key, required this.compact});
  final bool compact;

  Future<void> _pickCustom(BuildContext context, WidgetRef ref) async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1),
    );
    if (r != null) ref.read(cashFlowSelectionProvider.notifier).custom(r);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final sel = ref.watch(cashFlowSelectionProvider);
    final window = ref.watch(cashFlowWindowProvider);
    final async = ref.watch(flowProvider(window));
    final cur = ref.watch(primaryCurrencyProvider);
    final hidden = ref.watch(hideBalancesProvider);
    final weekStart = ref.watch(weekStartProvider);

    return ClayCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Cash flow', style: t.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final r in CashFlowRange.values)
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.sm),
                    child: ChoiceChip(
                      label: Text(r.label),
                      selected: sel.range == r,
                      onSelected: (_) {
                        if (r == CashFlowRange.custom) {
                          _pickCustom(context, ref);
                        } else {
                          ref
                              .read(cashFlowSelectionProvider.notifier)
                              .preset(r);
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            height: compact ? 140 : 220,
            child: async.when(
              loading: () => const LoadingSkeleton(height: 200),
              error: (_, _) => ErrorState(
                what: 'chart',
                onRetry: () => ref.invalidate(flowProvider),
              ),
              data: (txs) {
                final totals = totalsOf(txs);
                if (txs.isEmpty) {
                  return Center(
                    child: Text(
                      'No income or expenses in this period.',
                      style: t.bodySmall,
                    ),
                  );
                }
                final points = buildCashFlow(
                  txs,
                  window.from,
                  window.to,
                  weekStartDay: weekStart,
                );
                return Column(
                  children: [
                    Expanded(
                      child: Semantics(
                        label: hidden
                            ? 'Bar chart of income and expenses for the selected period.'
                            : 'Bar chart of income and expenses. Income ${Money(totals.income, cur).format()}, expenses ${Money(totals.expense, cur).format()}.',
                        image: true,
                        excludeSemantics: true,
                        child: RepaintBoundary(
                          child: _Chart(
                            points: points,
                            currency: cur,
                            granularity: granularityFor(window.from, window.to),
                            hidden: hidden,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _Legend(
                          color: AppColors.income,
                          text: hidden
                              ? 'Income'
                              : 'Income ${Money(totals.income, cur).format()}',
                        ),
                        _Legend(
                          color: AppColors.expense,
                          text: hidden
                              ? 'Expenses'
                              : 'Expenses ${Money(totals.expense, cur).format()}',
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.text});
  final Color color;
  final String text;
  @override
  Widget build(BuildContext context) => Flexible(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircleAvatar(radius: 5, backgroundColor: color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );
}

class _Chart extends StatelessWidget {
  const _Chart({
    required this.points,
    required this.currency,
    required this.granularity,
    required this.hidden,
  });
  final List<CashFlowPoint> points;
  final Currency currency;
  final Granularity granularity;
  final bool hidden;

  double _major(int minor) => minor / math.pow(10, currency.decimals);

  String _label(DateTime d) => switch (granularity) {
    Granularity.day => AppDates.numericMonthDay().format(d),
    Granularity.week => AppDates.numericMonthDay().format(d),
    Granularity.month => DateFormat.MMM().format(d),
  };

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final step = math.max(1, (points.length / 6).ceil());
    final barWidth = points.length > 20
        ? 4.0
        : (points.length > 10 ? 7.0 : 10.0);
    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        gridData: FlGridData(
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) => FlLine(
            color: p.textSecondary.withValues(alpha: 0.15),
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          leftTitles: const AxisTitles(),
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              getTitlesWidget: (v, meta) {
                final i = v.toInt();
                if (i < 0 || i >= points.length || i % step != 0) {
                  return const SizedBox.shrink();
                }
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    _label(points[i].start),
                    style: TextStyle(fontSize: 10, color: p.textSecondary),
                  ),
                );
              },
            ),
          ),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipItem: (group, gi, rod, ri) {
              final pt = points[group.x];
              final isIncome = ri == 0;
              final amount = isIncome ? pt.income : pt.expense;
              final value = hidden ? '•••' : Money(amount, currency).format();
              return BarTooltipItem(
                '${_label(pt.start)}\n${isIncome ? 'Income' : 'Expenses'}: $value',
                const TextStyle(color: Colors.white, fontSize: 12),
              );
            },
          ),
        ),
        barGroups: [
          for (var i = 0; i < points.length; i++)
            BarChartGroupData(
              x: i,
              barsSpace: 2,
              barRods: [
                BarChartRodData(
                  toY: _major(points[i].income),
                  color: AppColors.income,
                  width: barWidth,
                  borderRadius: BorderRadius.circular(2),
                ),
                BarChartRodData(
                  toY: _major(points[i].expense),
                  color: AppColors.expense,
                  width: barWidth,
                  borderRadius: BorderRadius.circular(2),
                ),
              ],
            ),
        ],
      ),
      duration: ChartMotion.duration(context),
      curve: Motion.ease,
    );
  }
}
