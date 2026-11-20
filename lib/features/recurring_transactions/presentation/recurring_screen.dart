import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../../design_system/components/empty_state.dart';
import '../../../design_system/components/money_text.dart';
import '../../settings/application/privacy_controller.dart';
import '../data/recurring_service.dart';
import '../domain/recurrence.dart';
import '../../../design_system/components/brand_loader.dart';

class RecurringScreen extends ConsumerWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(recurringRulesProvider);
    final pending =
        ref.watch(pendingOccurrencesProvider).value ??
        const <RecurringOccurrence>[];
    final hidden = ref.watch(hideBalancesProvider);
    final t = Theme.of(context).textTheme;
    final byId = {
      for (final r in rules.value ?? const <RecurringRule>[]) r.id: r,
    };
    final svc = ref.read(recurringServiceProvider);
    final df = DateFormat.yMMMd();

    return Scaffold(
      appBar: AppBar(title: const Text('Recurring transactions')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/recurring/new'),
        icon: const Icon(Icons.add),
        label: const Text('Add rule'),
      ),
      body: rules.when(
        loading: () => const Center(child: BrandLoader()),
        error: (_, _) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(recurringRulesProvider),
            child: const Text('Could not load rules. Retry'),
          ),
        ),
        data: (list) => ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            100,
          ),
          children: [
            if (pending.isNotEmpty) ...[
              Text('Waiting for you', style: t.titleMedium),
              for (final o in pending)
                if (byId[o.ruleId] != null)
                  Card(
                    child: ListTile(
                      title: Text(byId[o.ruleId]!.name),
                      subtitle: Text(
                        '${df.format(o.dueDate)} · ${hidden ? '••••' : Money(byId[o.ruleId]!.amountMinor, Currency.byCode(byId[o.ruleId]!.currencyCode)).format()}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Skip',
                            icon: const Icon(Icons.close),
                            onPressed: () => svc.skip(o.id),
                          ),
                          IconButton(
                            tooltip: 'Post now',
                            icon: const Icon(
                              Icons.check,
                              color: AppColors.success,
                            ),
                            onPressed: () async {
                              try {
                                await svc.confirm(o.id);
                              } on FinanceException catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(e.message)),
                                  );
                                }
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
              const SizedBox(height: AppSpacing.lg),
            ],
            if (list.isEmpty)
              const SizedBox(
                height: 360,
                child: EmptyState(
                  icon: Icons.autorenew,
                  title: 'No recurring rules',
                  message:
                      'Set up salary, rent or any repeating income and expense.',
                ),
              ),
            for (final r in list)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: Opacity(
                  opacity: r.isPaused ? 0.6 : 1,
                  child: ClayCard(
                    onTap: () => context.push('/recurring/${r.id}'),
                    semanticLabel: r.name,
                    child: Row(
                      children: [
                        Icon(
                          r.type == 'income'
                              ? Icons.arrow_circle_down
                              : Icons.arrow_circle_up,
                          color: r.type == 'income'
                              ? AppColors.income
                              : AppColors.expense,
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.name, style: t.titleMedium),
                              Text(
                                r.isPaused
                                    ? 'Paused'
                                    : '${Frequency.parse(r.frequency).label} · next ${DateFormat.MMMd().format(r.nextDue)}'
                                          '${r.autoPost ? ' · automatic' : ' · asks first'}',
                                style: t.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        MoneyText(
                          Money(r.amountMinor, Currency.byCode(r.currencyCode)),
                          hidden: hidden,
                          style: t.titleMedium,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
