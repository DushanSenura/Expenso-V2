import 'dart:async';

import 'package:flutter/material.dart';

import '../../../design_system/glass/glass_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/money/money.dart';
import '../../../core/utils/dialogs.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../transactions/presentation/transaction_list_view.dart';
import '../data/account_repository.dart';
import '../../../design_system/components/brand_loader.dart';

class AccountDetailScreen extends ConsumerWidget {
  const AccountDetailScreen({super.key, required this.accountId});
  final String accountId;

  Future<void> _adjust(
    BuildContext context,
    WidgetRef ref,
    AccountWithBalance a,
  ) async {
    final ctl = TextEditingController(
      text: Money(a.account.openingBalanceMinor, a.currency).toDecimalString(),
    );
    final repo = ref.read(accountRepositoryProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => GlassAlertDialog(
        title: const Text('Adjust opening balance'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'This changes the starting balance and is recorded in the audit log.',
            ),
            TextField(
              controller: ctl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(labelText: a.currency.code),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    disposeAfterDialog([ctl]);
    if (ok != true) return;
    try {
      await repo.adjustOpeningBalance(
        a.account.id,
        Money.parse(ctl.text, a.currency).minorUnits,
      );
    } on FormatException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final acct = ref.watch(accountProvider(accountId)).value;
    final totals = ref.watch(accountTotalsProvider(accountId)).value;
    if (acct == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: BrandLoader()),
      );
    }
    final t = Theme.of(context).textTheme;
    final cur = acct.currency;
    return Scaffold(
      appBar: AppBar(
        title: Text(acct.account.name),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) async {
              switch (v) {
                case 'edit':
                  unawaited(context.push('/accounts/$accountId/edit'));
                case 'adjust':
                  await _adjust(context, ref, acct);
                case 'archive':
                  await ref
                      .read(accountRepositoryProvider)
                      .setArchived(accountId, !acct.account.isArchived);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: Text('Edit')),
              const PopupMenuItem(
                value: 'adjust',
                child: Text('Adjust opening balance'),
              ),
              PopupMenuItem(
                value: 'archive',
                child: Text(acct.account.isArchived ? 'Unarchive' : 'Archive'),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: acct.account.isArchived
          ? null
          : FloatingActionButton(
              tooltip: 'Add transaction',
              onPressed: () =>
                  context.push('/transactions/new?account=$accountId'),
              child: const Icon(Icons.add),
            ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ClayCard(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Hero(
                      tag: 'account-$accountId',
                      child: const Icon(
                        Icons.account_balance_wallet,
                        color: AppColors.cyan,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text('Balance', style: t.bodySmall),
                    Text(acct.balance.format(), style: t.displayLarge),
                    if (acct.account.isArchived)
                      Text('Archived', style: t.bodySmall),
                    if (totals != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Income\n${Money(totals.income, cur).format()}',
                              style: t.bodyMedium?.copyWith(
                                color: AppColors.income,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              'Expenses\n${Money(totals.expense, cur).format()}',
                              style: t.bodyMedium?.copyWith(
                                color: AppColors.expense,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          Expanded(child: TransactionListView.forAccount(accountId)),
        ],
      ),
    );
  }
}
