import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/components/error_state.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../core/money/money.dart';
import '../../../../design_system/clay/clay_card.dart';
import '../../../../design_system/components/loading_skeleton.dart';
import '../../../../design_system/components/money_text.dart';
import '../../../../design_system/motion/animated_counter.dart';
import '../../../profile/data/primary_currency.dart';
import '../../../settings/application/privacy_controller.dart';
import '../../application/dashboard_providers.dart';
import '../../domain/dashboard_calculations.dart';

class BalanceCard extends ConsumerWidget {
  const BalanceCard({super.key, required this.compact});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final hidden = ref.watch(hideBalancesProvider);
    final total = ref.watch(totalBalanceProvider);
    final cur = ref.watch(primaryCurrencyProvider);
    final thisAsync = ref.watch(flowProvider(ref.watch(thisMonthProvider)));
    final lastAsync = ref.watch(flowProvider(ref.watch(lastMonthProvider)));

    final Widget body;
    if (thisAsync.isLoading || lastAsync.isLoading) {
      body = const LoadingSkeleton(height: 56);
    } else if (thisAsync.hasError || lastAsync.hasError) {
      body = ErrorState(
        compact: true,
        what: 'this month',
        onRetry: () => ref.invalidate(flowProvider),
      );
    } else {
      final now = totalsOf(thisAsync.value!);
      final prev = totalsOf(lastAsync.value!);
      final spendChange = percentChange(now.expense, prev.expense);
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _Stat(
                  label: 'Income',
                  money: Money(now.income, cur),
                  color: AppColors.income,
                  hidden: hidden,
                ),
              ),
              Expanded(
                child: _Stat(
                  label: 'Expenses',
                  money: Money(now.expense, cur),
                  color: AppColors.expense,
                  hidden: hidden,
                ),
              ),
              Expanded(
                child: _Stat(
                  label: 'Net',
                  money: Money(now.net, cur),
                  color: now.net >= 0 ? AppColors.income : AppColors.expense,
                  hidden: hidden,
                ),
              ),
            ],
          ),
          if (!compact) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              spendChange == null
                  ? 'No spending last month to compare with.'
                  : 'Spending ${spendChange >= 0 ? 'up' : 'down'} '
                        '${(spendChange.abs() * 100).toStringAsFixed(0)}% vs last month',
              style: t.bodySmall?.copyWith(
                color: spendChange == null
                    ? null
                    : (spendChange > 0 ? AppColors.expense : AppColors.income),
              ),
            ),
          ],
        ],
      );
    }

    return ClayCard(
      padding: EdgeInsets.all(compact ? AppSpacing.lg : AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Total Balance',
                  style: t.bodySmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: hidden ? 'Show balances' : 'Hide balances',
                icon: Icon(hidden ? Icons.visibility_off : Icons.visibility),
                onPressed: () =>
                    ref.read(hideBalancesProvider.notifier).toggle(),
              ),
            ],
          ),
          AnimatedMoneyText(
            money: total.total,
            hidden: hidden,
            style: t.displayLarge?.copyWith(fontSize: compact ? 28 : 34),
          ),
          if (total.excluded > 0)
            Text(
              '${total.excluded} account(s) in other currencies not included',
              style: t.bodySmall,
            ),
          const SizedBox(height: AppSpacing.lg),
          Text('This month', style: t.bodySmall),
          const SizedBox(height: AppSpacing.xs),
          body,
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.money,
    required this.color,
    required this.hidden,
  });
  final String label;
  final Money money;
  final Color color;
  final bool hidden;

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
          child: MoneyText(
            money,
            hidden: hidden,
            color: color,
            style: t.titleMedium,
          ),
        ),
      ],
    );
  }
}
