import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../design_system/components/error_state.dart';
import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../../design_system/components/brand_loader.dart';
import '../../../design_system/glass/glass_card.dart';
import '../../../design_system/glass/glass_dialog.dart';
import '../../profile/data/primary_currency.dart';
import '../../settings/application/privacy_controller.dart';
import '../../transactions/domain/transaction_input.dart';
import '../../transactions/presentation/transaction_list_view.dart';
import '../data/merchant_repository.dart';
import 'merchants_screen.dart';

class MerchantDetailScreen extends ConsumerWidget {
  const MerchantDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(merchantProvider(id));
    return async.when(
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const Center(child: BrandLoader()),
      ),
      error: (_, _) => Scaffold(
        appBar: AppBar(),
        body: ErrorState(
          what: 'this merchant',
          onRetry: () => ref.invalidate(merchantProvider(id)),
        ),
      ),
      data: (s) => s == null
          ? Scaffold(
              appBar: AppBar(),
              body: const Center(
                child: Text('This merchant no longer exists.'),
              ),
            )
          : _Body(summary: s),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.summary});
  final MerchantSummary summary;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final m = summary.merchant;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => GlassAlertDialog(
        title: const Text('Delete merchant?'),
        content: Text(
          summary.transactionCount == 0
              ? '“${m.name}” will be removed from your directory.'
              : '“${m.name}” has ${summary.transactionCount} transactions, so it '
                    'cannot be deleted. Archive it instead to hide it from '
                    'suggestions; your history is kept as it is.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          if (summary.transactionCount == 0)
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Delete'),
            ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await ref.read(merchantRepositoryProvider).delete(m.id);
      if (context.mounted) context.pop();
    } on FinanceException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = summary.merchant;
    final t = Theme.of(context).textTheme;
    final hidden = ref.watch(hideBalancesProvider);
    final primary = ref.watch(primaryCurrencyProvider);
    final df = AppDates.date();
    final currency = summary.spentByCurrency.containsKey(primary.code)
        ? primary.code
        : (summary.spentByCurrency.keys.firstOrNull ?? primary.code);
    return Scaffold(
      appBar: AppBar(
        title: Text(m.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showMerchantEditor(context, ref, existing: m),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'archive') {
                ref
                    .read(merchantRepositoryProvider)
                    .setArchived(m.id, !m.isArchived);
              } else {
                _delete(context, ref);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'archive',
                child: Text(m.isArchived ? 'Restore' : 'Archive'),
              ),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          GlassCard(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (m.isArchived)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: Text('Archived', style: t.labelLarge),
                    ),
                  Text('Total spent', style: t.bodySmall),
                  Text(
                    spentLabel(summary.spentByCurrency, hidden: hidden),
                    style: t.headlineMedium,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      Expanded(
                        child: _Stat(
                          'Transactions',
                          '${summary.transactionCount}',
                        ),
                      ),
                      Expanded(
                        child: _Stat(
                          'Last transaction',
                          summary.lastAt == null
                              ? '—'
                              : df.format(summary.lastAt!),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (summary.spentByCurrency.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            Text('Last 6 months ($currency)', style: t.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            _MonthlySpend(name: m.name, currencyCode: currency, hidden: hidden),
          ],
          const SizedBox(height: AppSpacing.lg),
          Text('Transactions', style: t.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            height: 420,
            child: TransactionListView(
              key: ValueKey('merchant-${m.id}-${m.name}'),
              filter: TransactionFilter(merchants: {m.name}),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.bodySmall),
        Text(value, style: t.titleMedium),
      ],
    );
  }
}

class _MonthlySpend extends ConsumerWidget {
  const _MonthlySpend({
    required this.name,
    required this.currencyCode,
    required this.hidden,
  });
  final String name;
  final String currencyCode;
  final bool hidden;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Re-read when the directory (and so the transactions) change.
    ref.watch(merchantDirectoryProvider((query: '', archived: true)));
    return FutureBuilder<List<MerchantMonth>>(
      future: ref
          .read(merchantRepositoryProvider)
          .monthlySpend(name, currencyCode),
      builder: (context, snap) {
        final months = snap.data;
        if (months == null) return const SizedBox(height: 120);
        final peak = months.fold<int>(
          0,
          (a, m) => m.spentMinor > a ? m.spentMinor : a,
        );
        final cur = Currency.byCode(currencyCode);
        return GlassCard(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              children: [
                for (final m in months)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 56,
                          child: Text(DateFormat.MMM().format(m.month)),
                        ),
                        Expanded(
                          child: LinearProgressIndicator(
                            value: peak == 0 ? 0 : m.spentMinor / peak,
                            minHeight: 8,
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        SizedBox(
                          width: 96,
                          child: Text(
                            hidden ? '••••' : Money(m.spentMinor, cur).format(),
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
