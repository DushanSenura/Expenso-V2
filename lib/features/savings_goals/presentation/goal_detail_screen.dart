import 'package:flutter/material.dart';

import '../../../core/utils/app_dates.dart';
import '../../../design_system/glass/glass_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/utils/dialogs.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../../design_system/components/money_text.dart';
import '../../../design_system/components/progress_ring.dart';
import '../../settings/application/privacy_controller.dart';
import '../data/goal_repository.dart';
import '../domain/goal_calculations.dart';
import '../../../design_system/components/brand_loader.dart';

class GoalDetailScreen extends ConsumerWidget {
  const GoalDetailScreen({super.key, required this.goalId});
  final String goalId;

  Future<void> _entry(
    BuildContext context,
    WidgetRef ref,
    GoalWithSaved g, {
    required bool withdraw,
  }) async {
    final amount = TextEditingController();
    final note = TextEditingController();
    String? error;
    final repo = ref.read(goalRepositoryProvider);
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => GlassAlertDialog(
          title: Text(withdraw ? 'Withdraw from goal' : 'Add contribution'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Amount (${g.currency.code})',
                  errorText: error,
                ),
              ),
              TextField(
                controller: note,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
              ),
              const SizedBox(height: AppSpacing.sm),
              const Text(
                'This sets money aside. It does not change any account balance.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () async {
                try {
                  final v = Money.parse(amount.text, g.currency).minorUnits;
                  await repo.addEntry(
                    goalId,
                    withdraw ? -v : v,
                    note: note.text,
                  );
                  if (c.mounted) Navigator.pop(c);
                } on FinanceException catch (e) {
                  setState(() => error = e.message);
                } on FormatException catch (e) {
                  setState(() => error = e.message);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    disposeAfterDialog([amount, note]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = ref.watch(goalProvider(goalId)).value;
    final entries =
        ref.watch(goalContributionsProvider(goalId)).value ?? const [];
    final hidden = ref.watch(hideBalancesProvider);
    if (g == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: BrandLoader()),
      );
    }
    final t = Theme.of(context).textTheme;
    final now = DateTime.now();
    final cur = g.currency;
    String fmt(int minor) => hidden ? '••••' : Money(minor, cur).format();
    final pace = averageMonthly([
      for (final e in entries) GoalEntry(e.amountMinor, e.occurredAt),
    ], now);
    final need = requiredMonthly(
      target: g.goal.targetMinor,
      saved: g.savedMinor,
      deadline: g.goal.deadline,
      now: now,
    );
    final eta = estimatedCompletion(
      target: g.goal.targetMinor,
      saved: g.savedMinor,
      monthlyPace: pace,
      now: now,
    );
    final df = AppDates.date();
    final archived = g.goal.isArchived;

    return Scaffold(
      appBar: AppBar(
        title: Text(g.goal.name),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.push('/goals/$goalId/edit'),
          ),
          IconButton(
            tooltip: archived ? 'Restore' : 'Archive',
            icon: Icon(
              archived ? Icons.unarchive_outlined : Icons.archive_outlined,
            ),
            onPressed: () =>
                ref.read(goalRepositoryProvider).setArchived(goalId, !archived),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          ClayCard(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Row(
              children: [
                Hero(
                  tag: 'goal-$goalId',
                  child: ProgressRing(
                    value: g.ratio,
                    color: g.completed ? AppColors.success : AppColors.cyan,
                    size: 110,
                    stroke: 12,
                    child: Text(
                      '${(g.ratio * 100).round()}%',
                      style: t.titleMedium,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xl),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MoneyText(
                        g.saved,
                        hidden: hidden,
                        style: t.headlineMedium,
                      ),
                      Text('of ${fmt(g.goal.targetMinor)}', style: t.bodySmall),
                      if (g.goal.deadline != null)
                        Text(
                          'Deadline ${df.format(g.goal.deadline!)}',
                          style: t.bodySmall,
                        ),
                      if (archived) Text('Archived', style: t.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (!archived) ...[
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Contribute'),
                    onPressed: () => _entry(context, ref, g, withdraw: false),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.remove),
                    label: const Text('Withdraw'),
                    onPressed: g.savedMinor > 0
                        ? () => _entry(context, ref, g, withdraw: true)
                        : null,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          ClayCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Progress outlook', style: t.titleMedium),
                const SizedBox(height: AppSpacing.sm),
                if (need != null)
                  Text('Needed per month for the deadline: ${fmt(need)}'),
                Text(
                  'Recent pace: ${pace > 0 ? '${fmt(pace)} per month' : 'no contributions yet'}',
                ),
                if (eta != null)
                  Text('Estimated completion at this pace: ${df.format(eta)}'),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  recommendationFor(
                    target: g.goal.targetMinor,
                    saved: g.savedMinor,
                    deadline: g.goal.deadline,
                    monthlyPace: pace,
                    now: now,
                    fmt: fmt,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Estimates only; they assume your recent saving continues.',
                  style: t.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          ClayCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Milestones', style: t.titleMedium),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (final m in milestones(
                      g.goal.targetMinor,
                      g.savedMinor,
                    ))
                      Column(
                        children: [
                          Icon(
                            m.reached
                                ? Icons.emoji_events
                                : Icons.emoji_events_outlined,
                            color: m.reached ? AppColors.warning : null,
                          ),
                          Text('${m.percent}%', style: t.bodySmall),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('History', style: t.titleMedium),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text('No contributions yet.', style: t.bodySmall),
            ),
          for (final e in entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                e.amountMinor > 0
                    ? Icons.arrow_circle_up
                    : Icons.arrow_circle_down,
                color: e.amountMinor > 0 ? AppColors.income : AppColors.expense,
              ),
              title: Text(
                '${e.amountMinor > 0 ? '+' : '-'}${fmt(e.amountMinor.abs())}',
              ),
              subtitle: Text(
                '${AppDates.date().add_jm().format(e.occurredAt)}'
                '${e.source == 'automation' ? ' · automatic' : ''}'
                '${e.note == null ? '' : ' · ${e.note}'}',
              ),
            ),
        ],
      ),
    );
  }
}
