import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../design_system/clay/clay_card.dart';
import '../../../../design_system/components/loading_skeleton.dart';
import '../../../../design_system/components/money_text.dart';
import '../../../accounts/data/account_repository.dart';
import '../../../settings/application/privacy_controller.dart';

class AccountsCarousel extends ConsumerWidget {
  const AccountsCarousel({super.key, required this.compact});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final async = ref.watch(accountsProvider);
    final hidden = ref.watch(hideBalancesProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Accounts',
                style: t.titleMedium,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            TextButton(
              onPressed: () => context.push('/accounts'),
              child: const Text('Manage'),
            ),
          ],
        ),
        SizedBox(
          height:
              (compact ? 104 : 124) *
              MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.8),
          child: async.when(
            loading: () => const LoadingSkeleton(height: 110),
            error: (_, _) => Center(
              child: TextButton(
                onPressed: () => ref.invalidate(accountsProvider),
                child: const Text('Could not load accounts. Retry'),
              ),
            ),
            data: (list) {
              if (list.isEmpty) {
                return ClayCard(
                  onTap: () => context.push('/accounts/new'),
                  child: const Center(child: Text('Add your first account')),
                );
              }
              return ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                itemCount: list.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: AppSpacing.md),
                itemBuilder: (context, i) {
                  final a = list[i];
                  return SizedBox(
                    width: 190,
                    child: ClayCard(
                      onTap: () => context.push('/accounts/${a.account.id}'),
                      semanticLabel: a.account.name,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Hero(
                                tag: 'account-${a.account.id}',
                                child: const Icon(
                                  Icons.account_balance_wallet,
                                  color: AppColors.cyan,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  a.account.name,
                                  style: t.titleMedium,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            '${AccountType.label(a.account.type)} · ${a.account.currencyCode}'
                            '${a.account.institution == null ? '' : ' · ${a.account.institution}'}',
                            style: t.bodySmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: MoneyText(
                              a.balance,
                              hidden: hidden,
                              style: t.titleMedium,
                              color: a.balanceMinor < 0
                                  ? AppColors.expense
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
