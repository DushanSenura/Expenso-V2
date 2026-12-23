import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/money/money.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../../design_system/motion/chart_transitions.dart';
import '../../../design_system/motion/motion_tokens.dart';

/// Titled clay card used by report sections.
class ReportSection extends StatelessWidget {
  const ReportSection({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
  });
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: ClayCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: t.titleMedium)),
                ?trailing,
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            child,
          ],
        ),
      ),
    );
  }
}

/// "+12% vs previous" style indicator. For spending, an increase is bad
/// (pass [upIsGood] false).
class TrendLabel extends StatelessWidget {
  const TrendLabel({
    super.key,
    required this.change,
    this.upIsGood = true,
    this.suffix = 'vs previous period',
  });
  final double? change;
  final bool upIsGood;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    if (change == null) {
      return Text('No earlier data to compare', style: t.bodySmall);
    }
    final up = change! > 0;
    final good = change == 0 ? null : (up == upIsGood);
    final color = good == null
        ? null
        : (good ? AppColors.income : AppColors.expense);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          up ? Icons.arrow_upward : Icons.arrow_downward,
          size: 14,
          color: color,
        ),
        const SizedBox(width: 2),
        Flexible(
          child: Text(
            '${(change!.abs() * 100).round()}% $suffix',
            style: t.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

class LabeledValue extends StatelessWidget {
  const LabeledValue(this.label, this.value, {super.key, this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.bodySmall),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: t.titleMedium?.copyWith(color: color)),
        ),
      ],
    );
  }
}

class KeyValueRow extends StatelessWidget {
  const KeyValueRow(this.label, this.value, {super.key});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        const SizedBox(width: 8),
        Flexible(child: Text(value, textAlign: TextAlign.end)),
      ],
    ),
  );
}

/// Line chart of money values over time with tooltips. [values] are in minor
/// units of [currency]; [labels] are the x labels (same length).
class MoneyLineChart extends StatelessWidget {
  const MoneyLineChart({
    super.key,
    required this.values,
    required this.labels,
    required this.currency,
    this.color = AppColors.cyan,
    this.hidden = false,
    this.height = 180,
    this.dashed = false,
  });
  final List<int> values;
  final List<String> labels;
  final Currency currency;
  final Color color;
  final bool hidden;
  final double height;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    if (values.length < 2) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            'Not enough history yet.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      );
    }
    final p = context.palette;
    final div = math.pow(10, currency.decimals);
    final step = math.max(1, (values.length / 5).ceil());
    return Semantics(
      image: true,
      excludeSemantics: true,
      label: hidden
          ? 'Line chart from ${labels.first} to ${labels.last}.'
          : 'Line chart from ${labels.first} to ${labels.last}, '
                'starting at ${Money(values.first, currency).format()} and '
                'ending at ${Money(values.last, currency).format()}.',
      child: RepaintBoundary(
        child: SizedBox(
          height: height,
          child: LineChart(
            LineChartData(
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
                      if (v != i.toDouble() ||
                          i < 0 ||
                          i >= labels.length ||
                          i % step != 0) {
                        return const SizedBox.shrink();
                      }
                      return SideTitleWidget(
                        meta: meta,
                        child: Text(
                          labels[i],
                          style: TextStyle(
                            fontSize: 10,
                            color: p.textSecondary,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipItems: (spots) => [
                    for (final s in spots)
                      LineTooltipItem(
                        '${labels[s.x.toInt()]}\n${hidden ? '••••' : Money(values[s.x.toInt()], currency).format()}',
                        const TextStyle(color: Colors.white, fontSize: 12),
                      ),
                  ],
                ),
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: [
                    for (var i = 0; i < values.length; i++)
                      FlSpot(i.toDouble(), values[i] / div),
                  ],
                  isCurved: false,
                  color: color,
                  barWidth: 3,
                  dotData: FlDotData(show: values.length <= 14),
                  dashArray: dashed ? [6, 4] : null,
                  belowBarData: BarAreaData(
                    show: true,
                    color: color.withValues(alpha: 0.12),
                  ),
                ),
              ],
            ),
            duration: ChartMotion.duration(context),
            curve: Motion.ease,
          ),
        ),
      ),
    );
  }
}

String shortMonth(DateTime d) => DateFormat.MMM().format(d);
