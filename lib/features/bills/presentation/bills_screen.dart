import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../core/money/money.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../../design_system/components/empty_state.dart';
import '../../../design_system/components/money_text.dart';
import '../../recurring_transactions/domain/recurrence.dart';
import '../../settings/application/privacy_controller.dart';
import '../data/bill_repository.dart';
import '../domain/bill_status.dart';
import 'obligation_detail_screen.dart';
import '../../../design_system/components/brand_loader.dart';

class BillsScreen extends ConsumerWidget {
  const BillsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(billsProvider);
    final hidden = ref.watch(hideBalancesProvider);
    final t = Theme.of(context).textTheme;
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('Bills')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/bills/new'),
        icon: const Icon(Icons.add),
        label: const Text('Add bill'),
      ),
      body: async.when(
        loading: () => const Center(child: BrandLoader()),
        error: (_, _) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(billsProvider),
            child: const Text('Could not load bills. Retry'),
          ),
        ),
        data: (bills) {
          if (bills.isEmpty) {
            return const EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'No bills yet',
              message: 'Add your recurring bills so nothing gets missed.',
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              100,
            ),
            children: [
              for (final b in bills)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: ClayCard(
                    onTap: () => context.push('/bills/${b.id}'),
                    semanticLabel: b.name,
                    child: Row(
                      children: [
                        Builder(
                          builder: (_) {
                            final s = billStatus(
                              nextDue: b.nextDue,
                              reminderDays: b.reminderDays,
                              now: now,
                            );
                            return Icon(
                              Icons.circle,
                              size: 14,
                              color: billStatusColor(s),
                            );
                          },
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(b.name, style: t.titleMedium),
                              Text(() {
                                final s = billStatus(
                                  nextDue: b.nextDue,
                                  reminderDays: b.reminderDays,
                                  now: now,
                                );
                                if (b.nextDue == null) return 'Paid';
                                final d = daysBetween(now, b.nextDue!);
                                final when = d < 0
                                    ? '${-d} day(s) overdue'
                                    : d == 0
                                    ? 'due today'
                                    : 'due in $d day(s)';
                                return '${s.label} · $when · ${DateFormat.MMMd().format(b.nextDue!)}';
                              }(), style: t.bodySmall),
                            ],
                          ),
                        ),
                        MoneyText(
                          Money(b.amountMinor, Currency.byCode(b.currencyCode)),
                          hidden: hidden,
                          style: t.titleMedium,
                        ),
                      ],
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
