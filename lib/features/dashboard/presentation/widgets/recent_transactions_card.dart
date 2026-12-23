import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../design_system/components/error_state.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../core/database/app_database.dart';
import '../../../../design_system/clay/clay_card.dart';
import '../../../../design_system/components/loading_skeleton.dart';
import '../../../../design_system/components/transaction_tile.dart';
import '../../../accounts/data/account_repository.dart';
import '../../../categories/data/category_repository.dart';
import '../../../settings/application/privacy_controller.dart';
import '../../../transactions/presentation/transaction_list_view.dart';
import '../../application/dashboard_providers.dart';

class RecentTransactionsCard extends ConsumerWidget {
  const RecentTransactionsCard({super.key, required this.compact});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final async = ref.watch(recentTransactionsProvider(compact ? 3 : 5));
    final cats = {
      for (final c in ref.watch(allCategoriesProvider).value ?? <Category>[])
        c.id: c,
    };
    final accts = {
      for (final a
          in ref.watch(allAccountsProvider).value ??
              const <AccountWithBalance>[])
        a.account.id: a.account,
    };
    final hidden = ref.watch(hideBalancesProvider);

    return ClayCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Recent transactions',
                  style: t.titleMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton(
                onPressed: () => context.go(RouteNames.transactions),
                child: const Text('See all'),
              ),
            ],
          ),
          async.when(
            loading: () => const LoadingSkeleton(height: 120),
            error: (_, _) => ErrorState(
              compact: true,
              what: 'transactions',
              onRetry: () => ref.invalidate(recentTransactionsProvider),
            ),
            data: (list) {
              if (list.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Center(
                    child: Text('No transactions yet.', style: t.bodySmall),
                  ),
                );
              }
              return Column(
                children: [
                  for (final tx in list)
                    TransactionTile(
                      tx: tx,
                      hidden: hidden,
                      category: tx.categoryId == null
                          ? null
                          : cats[tx.categoryId],
                      title: transactionTitle(
                        tx,
                        tx.categoryId == null ? null : cats[tx.categoryId],
                        accts,
                        tx.type == 'expense' && tx.categoryId == null,
                      ),
                      subtitle:
                          '${accts[tx.accountId]?.name ?? 'Account'} · ${AppDates.monthDay().add_jm().format(tx.occurredAt)}',
                      onTap: () => context.push('/transactions/${tx.id}'),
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
