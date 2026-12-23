import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../design_system/components/error_state.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/money/money.dart';
import '../../../../design_system/clay/clay_card.dart';
import '../../../../design_system/components/category_icon.dart';
import '../../../../design_system/components/loading_skeleton.dart';
import '../../../../design_system/components/money_text.dart';
import '../../../../design_system/motion/chart_transitions.dart';
import '../../../../design_system/motion/motion_tokens.dart';
import '../../../categories/data/category_repository.dart';
import '../../../profile/data/primary_currency.dart';
import '../../../settings/application/privacy_controller.dart';
import '../../../transactions/application/transaction_list_controller.dart';
import '../../../transactions/domain/transaction_input.dart';
import '../../application/dashboard_providers.dart';
import '../../domain/dashboard_calculations.dart';

/// This month's spending by category as an interactive donut.
class SpendingCard extends ConsumerStatefulWidget {
  const SpendingCard({super.key, required this.compact});
  final bool compact;
  @override
  ConsumerState<SpendingCard> createState() => _SpendingCardState();
}

class _SpendingCardState extends ConsumerState<SpendingCard> {
  int? _selected;

  void _inspect(CategorySlice slice, DateWindow month) {
    ref
        .read(transactionFilterProvider.notifier)
        .set(
          TransactionFilter(
            types: const {TxType.expense},
            categoryIds: {slice.categoryId},
            from: month.from,
            to: month.to,
          ),
        );
    context.go(RouteNames.transactions);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final month = ref.watch(thisMonthProvider);
    final txAsync = ref.watch(flowProvider(month));
    final splitAsync = ref.watch(splitsProvider(month));
    final cats = {
      for (final c in ref.watch(allCategoriesProvider).value ?? <Category>[])
        c.id: c,
    };
    final cur = ref.watch(primaryCurrencyProvider);
    final hidden = ref.watch(hideBalancesProvider);

    Widget content;
    if (txAsync.isLoading || splitAsync.isLoading) {
      content = const LoadingSkeleton(height: 160);
    } else if (txAsync.hasError || splitAsync.hasError) {
      content = ErrorState(
        compact: true,
        what: 'spending',
        onRetry: () {
          ref.invalidate(flowProvider);
          ref.invalidate(splitsProvider);
        },
      );
    } else {
      final slices = spendingByCategory(
        txAsync.value!,
        splitAsync.value!,
        parentOf: ref.watch(categoryTreeProvider).parentOf,
      );
      final total = slices.fold<int>(0, (a, s) => a + s.amountMinor);
      if (slices.isEmpty) {
        content = Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Center(
            child: Text('No spending recorded this month.', style: t.bodySmall),
          ),
        );
      } else {
        final sel = (_selected != null && _selected! < slices.length)
            ? _selected
            : null;
        Color colorOf(CategorySlice s) =>
            Color(cats[s.categoryId]?.colorValue ?? 0xFF94A3B8);
        content = Column(
          children: [
            ExcludeSemantics(
              child: SizedBox(
                height: widget.compact ? 140 : 190,
                child: RepaintBoundary(
                  child: PieChart(
                    PieChartData(
                      centerSpaceRadius: widget.compact ? 36 : 54,
                      sectionsSpace: 2,
                      pieTouchData: PieTouchData(
                        touchCallback: (event, resp) {
                          final i = resp?.touchedSection?.touchedSectionIndex;
                          if (event is FlTapUpEvent && i != null && i >= 0) {
                            setState(
                              () => _selected = i == _selected ? null : i,
                            );
                          }
                        },
                      ),
                      sections: [
                        for (var i = 0; i < slices.length; i++)
                          PieChartSectionData(
                            value: slices[i].amountMinor.toDouble(),
                            color: colorOf(slices[i]),
                            title: '',
                            radius: i == sel ? 34 : 26,
                          ),
                      ],
                    ),
                    duration: ChartMotion.duration(context),
                    curve: Motion.ease,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (
              var i = 0;
              i < slices.length && i < (widget.compact ? 4 : 8);
              i++
            )
              InkWell(
                onTap: () => setState(() => _selected = i == sel ? null : i),
                child: Container(
                  color: i == sel
                      ? colorOf(slices[i]).withValues(alpha: 0.12)
                      : null,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      CategoryIcon(
                        iconKey: cats[slices[i].categoryId]?.iconKey ?? 'other',
                        color: colorOf(slices[i]),
                        size: 32,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Text(
                          cats[slices[i].categoryId]?.name ?? 'Category',
                        ),
                      ),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: MoneyText(
                            Money(slices[i].amountMinor, cur),
                            hidden: hidden,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: AppSpacing.sm),
                        child: Text(
                          '${(slices[i].amountMinor * 100 / total).toStringAsFixed(0)}%',
                          textAlign: TextAlign.end,
                          style: t.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (sel != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  icon: const Icon(Icons.list_alt),
                  label: Text(
                    'View ${cats[slices[sel].categoryId]?.name ?? ''} transactions',
                  ),
                  onPressed: () => _inspect(slices[sel], month),
                ),
              ),
          ],
        );
      }
    }

    return ClayCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Spending this month', style: t.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          content,
        ],
      ),
    );
  }
}
