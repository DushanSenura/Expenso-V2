import 'package:flutter/material.dart';

import '../../../design_system/components/error_state.dart';
import '../../../core/utils/app_dates.dart';
import '../../../design_system/glass/glass_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../core/database/app_database.dart';
import '../../../core/money/money.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../accounts/data/account_repository.dart';
import '../../categories/data/category_repository.dart';
import '../data/transaction_repository.dart';
import '../domain/transaction_input.dart';
import 'receipt_widgets.dart';
import 'transaction_form_screen.dart';
import '../../../design_system/components/brand_loader.dart';

class TransactionDetailScreen extends ConsumerWidget {
  const TransactionDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(transactionDetailProvider(id));
    return async.when(
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const Center(child: BrandLoader()),
      ),
      error: (_, _) => Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This transaction no longer exists.')),
      ),
      data: (d) => _Body(detail: d),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.detail});
  final TransactionDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tx = detail.tx;
    final t = Theme.of(context).textTheme;
    final cur = Currency.byCode(tx.currencyCode);
    final cats = {
      for (final c in ref.watch(allCategoriesProvider).value ?? <Category>[])
        c.id: c,
    };
    final accts = {
      for (final a
          in ref.watch(allAccountsProvider).value ??
              const <AccountWithBalance>[])
        a.account.id: a,
    };

    Widget row(String label, String? value) => value == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 110, child: Text(label, style: t.bodySmall)),
                Expanded(child: Text(value)),
              ],
            ),
          );

    String? toAmount;
    final dest = accts[tx.toAccountId];
    if (tx.toAmountMinor != null && dest != null) {
      toAmount = Money(tx.toAmountMinor!, dest.currency).format();
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(tx.type[0].toUpperCase() + tx.type.substring(1)),
        actions: [
          IconButton(
            tooltip: 'Duplicate',
            icon: const Icon(Icons.copy_outlined),
            onPressed: () async {
              final copy = TransactionInput(
                type: tx.type,
                amountMinor: tx.amountMinor,
                currencyCode: tx.currencyCode,
                accountId: tx.accountId,
                toAccountId: tx.toAccountId,
                toAmountMinor: tx.toAmountMinor,
                categoryId: tx.categoryId,
                merchant: tx.merchant,
                description: tx.description,
                notes: tx.notes,
                occurredAt: DateTime.now(),
                tags: detail.tagNames,
                splits: [
                  for (final s in detail.splits)
                    SplitInput(s.categoryId, s.amountMinor),
                ],
              );
              final repo = ref.read(transactionRepositoryProvider);
              final messenger = ScaffoldMessenger.of(context);
              await repo.add(copy);
              messenger.showSnackBar(
                const SnackBar(content: Text('Duplicated with today’s date')),
              );
            },
          ),
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.push('/transactions/${tx.id}/edit'),
          ),
          IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => GlassAlertDialog(
                  title: const Text('Delete transaction?'),
                  content: const Text('You can undo this right after.'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Cancel'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              );
              if (ok != true || !context.mounted) return;
              final repo = ref.read(transactionRepositoryProvider);
              final snap = await repo.delete(tx.id);
              if (!context.mounted) return;
              final messenger = ScaffoldMessenger.of(context);
              context.pop();
              messenger.showSnackBar(
                SnackBar(
                  content: const Text('Transaction deleted'),
                  action: SnackBarAction(
                    label: 'Undo',
                    onPressed: () => repo.restore(snap),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          ClayCard(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Money(tx.amountMinor, cur).format(),
                  style: t.displayLarge,
                ),
                const SizedBox(height: AppSpacing.md),
                row('Account', accts[tx.accountId]?.account.name),
                if (tx.type == TxType.transfer) ...[
                  row('To account', dest?.account.name),
                  row('Amount received', toAmount),
                ],
                row(
                  'Category',
                  tx.categoryId == null ? null : cats[tx.categoryId]?.name,
                ),
                row('Merchant', tx.merchant),
                row('Description', tx.description),
                row(
                  'Date',
                  AppDates.weekdayDate().add_jm().format(tx.occurredAt),
                ),
                row('Notes', tx.notes),
                row(
                  'Tags',
                  detail.tagNames.isEmpty ? null : detail.tagNames.join(', '),
                ),
              ],
            ),
          ),
          if (tx.receiptFile != null) ...[
            const SizedBox(height: AppSpacing.lg),
            Text('Receipt', style: t.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: ReceiptThumb(fileName: tx.receiptFile!, size: 120),
            ),
          ],
          if (detail.splits.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            Text('Split', style: t.titleMedium),
            for (final s in detail.splits)
              ListTile(
                title: Text(cats[s.categoryId]?.name ?? 'Category'),
                trailing: Text(Money(s.amountMinor, cur).format()),
              ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Created ${AppDates.date().add_jm().format(tx.createdAt)} · '
            'Updated ${AppDates.date().add_jm().format(tx.updatedAt)}',
            style: t.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Loads the transaction then shows the editing form.
class TransactionEditScreen extends ConsumerWidget {
  const TransactionEditScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(transactionDetailProvider(id))
        .when(
          loading: () => Scaffold(
            appBar: AppBar(),
            body: const Center(child: BrandLoader()),
          ),
          error: (_, _) => Scaffold(
            appBar: AppBar(),
            body: ErrorState(
              what: 'this transaction',
              onRetry: () => ref.invalidate(transactionDetailProvider(id)),
            ),
          ),
          data: (d) => TransactionFormScreen(initial: d),
        );
  }
}
