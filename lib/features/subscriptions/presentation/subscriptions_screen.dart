import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design_system/components/error_state.dart';
import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/money/money.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../../design_system/components/empty_state.dart';
import '../../../design_system/components/money_text.dart';
import '../../profile/data/primary_currency.dart';
import '../../recurring_transactions/domain/recurrence.dart';
import '../../settings/application/privacy_controller.dart';
import '../data/subscription_repository.dart';
import '../domain/subscription_analytics.dart';
import '../../../design_system/components/brand_loader.dart';

class SubscriptionsScreen extends ConsumerWidget {
  const SubscriptionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(subscriptionsProvider);
    final cur = ref.watch(primaryCurrencyProvider);
    final hidden = ref.watch(hideBalancesProvider);
    final t = Theme.of(context).textTheme;
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('Subscriptions')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/subscriptions/new'),
        icon: const Icon(Icons.add),
        label: const Text('Add subscription'),
      ),
      body: async.when(
        loading: () => const Center(child: BrandLoader()),
        error: (_, _) => ErrorState(
          what: 'subscriptions',
          onRetry: () => ref.invalidate(subscriptionsProvider),
        ),
        data: (list) {
          if (list.isEmpty) {
            return const EmptyState(
              icon: Icons.subscriptions_outlined,
              title: 'No subscriptions',
              message:
                  'Track streaming, software and other recurring services.',
            );
          }
          final s = summarize(list, cur.code, now);
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              100,
            ),
            children: [
              ClayCard(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${s.activeCount} active', style: t.bodySmall),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: MoneyText(
                        Money(s.monthlyMinor, cur),
                        hidden: hidden,
                        style: t.headlineMedium,
                      ),
                    ),
                    Text(
                      'per month · ${hidden ? '••••' : Money(s.annualMinor, cur).format()} per year',
                      style: t.bodySmall,
                    ),
                    if (s.excludedCount > 0)
                      Text(
                        '${s.excludedCount} in other currencies not included in totals',
                        style: t.bodySmall,
                      ),
                    if (s.topByCost.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.md),
                      Text('Most expensive', style: t.bodySmall),
                      for (final x in s.topByCost)
                        Row(
                          children: [
                            Expanded(child: Text(x.name)),
                            FlexibleMoney(
                              Money(subscriptionMonthly(x), cur),
                              hidden: hidden,
                              style: t.bodySmall,
                            ),
                            Text(' /mo', style: t.bodySmall),
                          ],
                        ),
                    ],
                    if (s.upcoming.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.md),
                      Text('Renewing in the next 30 days', style: t.bodySmall),
                      for (final x in s.upcoming.take(4))
                        Text(
                          '${x.name} · ${AppDates.monthDay().format(x.nextRenewal)}',
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              for (final x in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: Opacity(
                    opacity: x.isActive ? 1 : 0.55,
                    child: ClayCard(
                      onTap: () => context.push('/subscriptions/${x.id}'),
                      semanticLabel: x.name,
                      child: Row(
                        children: [
                          const Icon(Icons.subscriptions_outlined),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(x.name, style: t.titleMedium),
                                Text(
                                  x.isActive
                                      ? '${Frequency.parse(x.cycle).label} · renews ${AppDates.monthDay().format(x.nextRenewal)}'
                                      : 'Cancelled',
                                  style: t.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          FlexibleMoney(
                            Money(
                              x.amountMinor,
                              Currency.byCode(x.currencyCode),
                            ),
                            hidden: hidden,
                            style: t.titleMedium,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
