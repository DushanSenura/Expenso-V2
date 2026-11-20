import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../../design_system/components/empty_state.dart';
import '../data/account_repository.dart';
import '../../../design_system/components/brand_loader.dart';

class AccountsScreen extends ConsumerStatefulWidget {
  const AccountsScreen({super.key});
  @override
  ConsumerState<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends ConsumerState<AccountsScreen> {
  bool _showArchived = false;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(allAccountsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Accounts'),
        actions: [
          IconButton(
            tooltip: _showArchived ? 'Hide archived' : 'Show archived',
            icon: Icon(
              _showArchived ? Icons.visibility : Icons.visibility_off_outlined,
            ),
            onPressed: () => setState(() => _showArchived = !_showArchived),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/accounts/new'),
        icon: const Icon(Icons.add),
        label: const Text('Add account'),
      ),
      body: async.when(
        loading: () => const Center(child: BrandLoader()),
        error: (_, _) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(allAccountsProvider),
            child: const Text('Could not load accounts. Retry'),
          ),
        ),
        data: (all) {
          final list = all
              .where((a) => _showArchived || !a.account.isArchived)
              .toList();
          if (list.isEmpty) {
            return const EmptyState(
              icon: Icons.account_balance_wallet_outlined,
              title: 'No accounts yet',
              message: 'Add your cash, bank or card accounts to get started.',
            );
          }
          final active = list.where((a) => !a.account.isArchived).toList();
          final archived = list.where((a) => a.account.isArchived).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              100,
            ),
            children: [
              if (active.length > 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Text(
                    'Long-press and drag to reorder',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              _ReorderList(accounts: active),
              if (archived.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Archived',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                for (final a in archived) _AccountCard(a),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _ReorderList extends ConsumerWidget {
  const _ReorderList({required this.accounts});
  final List<AccountWithBalance> accounts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ReorderableListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: true,
      onReorderItem: (from, to) {
        final ids = accounts.map((a) => a.account.id).toList();
        ids.insert(to, ids.removeAt(from));
        ref.read(accountRepositoryProvider).reorder(ids);
      },
      children: [
        for (final a in accounts)
          Padding(
            key: ValueKey(a.account.id),
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: _AccountCard(a),
          ),
      ],
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard(this.a);
  final AccountWithBalance a;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final neg = a.balanceMinor < 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: ClayCard(
        onTap: () => context.push('/accounts/${a.account.id}'),
        semanticLabel: a.account.name,
        child: Row(
          children: [
            Hero(
              tag: 'account-${a.account.id}',
              child: const Icon(
                Icons.account_balance_wallet,
                color: AppColors.cyan,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.account.name, style: t.titleMedium),
                  Text(
                    [
                      AccountType.label(a.account.type),
                      if (a.account.institution != null) a.account.institution!,
                      a.account.currencyCode,
                      if (a.account.isLiability) 'Liability',
                    ].join(' · '),
                    style: t.bodySmall,
                  ),
                ],
              ),
            ),
            Text(
              a.balance.format(),
              style: t.titleMedium?.copyWith(
                color: neg ? AppColors.expense : null,
                fontFeatures: AppTypography.tabular,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
