import 'package:flutter/material.dart';

import '../../../design_system/glass/glass_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../core/utils/dialogs.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../../design_system/clay/clay_card.dart';
import '../../../design_system/components/empty_state.dart';
import '../../../design_system/components/loading_skeleton.dart';
import '../../../design_system/components/money_text.dart';
import '../../../design_system/components/progress_ring.dart';
import '../../categories/data/category_repository.dart';
import '../../settings/application/privacy_controller.dart';
import '../data/budget_repository.dart';
import '../domain/budget_calculations.dart';
import 'budget_ui.dart';

class BudgetsScreen extends ConsumerWidget {
  const BudgetsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(budgetProgressProvider);
    final th = ref.watch(budgetThresholdsProvider);
    final cats = {
      for (final c in ref.watch(allCategoriesProvider).value ?? <Category>[])
        c.id: c,
    };
    final hidden = ref.watch(hideBalancesProvider);
    final t = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: async.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: LoadingSkeleton(height: 160),
          ),
          error: (_, _) => Center(
            child: TextButton(
              onPressed: () => ref.invalidate(budgetProgressProvider),
              child: const Text('Could not load budgets. Retry'),
            ),
          ),
          data: (list) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                160,
              ),
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Budgets', style: t.headlineMedium)),
                    IconButton(
                      tooltip: 'Status thresholds',
                      icon: const Icon(Icons.tune),
                      onPressed: () => _editThresholds(context, ref),
                    ),
                  ],
                ),
                if (list.isEmpty)
                  const SizedBox(
                    height: 360,
                    child: EmptyState(
                      icon: Icons.pie_chart_outline,
                      title: 'No budgets yet',
                      message:
                          'Set a spending limit for everything or for a single category.',
                    ),
                  )
                else ...[
                  _Overview(list: list, hidden: hidden, th: th),
                  _Alerts(list: list, th: th, cats: cats),
                  const SizedBox(height: AppSpacing.md),
                  for (final b in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: _BudgetCard(
                        b: b,
                        th: th,
                        cats: cats,
                        hidden: hidden,
                      ),
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _editThresholds(BuildContext context, WidgetRef ref) async {
    final cur = ref.read(budgetThresholdsProvider);
    final caution = TextEditingController(
      text: (cur.caution * 100).round().toString(),
    );
    final critical = TextEditingController(
      text: (cur.critical * 100).round().toString(),
    );
    String? error;
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => GlassAlertDialog(
          title: const Text('Budget status thresholds'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Percent of the limit at which a budget changes status. At 100% it is exceeded.',
              ),
              TextField(
                controller: caution,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Caution from (%)',
                ),
              ),
              TextField(
                controller: critical,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Critical from (%)',
                  errorText: error,
                ),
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
                final a = int.tryParse(caution.text);
                final b = int.tryParse(critical.text);
                try {
                  if (a == null || b == null) {
                    throw const FinanceException('Enter whole numbers.');
                  }
                  await ref.read(budgetThresholdsProvider.notifier).set(a, b);
                  if (c.mounted) Navigator.pop(c);
                } on FinanceException catch (e) {
                  setState(() => error = e.message);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    disposeAfterDialog([caution, critical]);
  }
}

/// Monthly overview: uses the overall monthly budget if there is one,
/// otherwise the sum of monthly category budgets (never both, to avoid
/// counting the same spending twice).
class _Overview extends StatelessWidget {
  const _Overview({required this.list, required this.hidden, required this.th});
  final List<BudgetProgress> list;
  final bool hidden;
  final BudgetThresholds th;

  @override
  Widget build(BuildContext context) {
    final monthly = list
        .where((b) => b.period == BudgetPeriod.monthly)
        .toList();
    if (monthly.isEmpty) return const SizedBox.shrink();
    final overall = monthly.where((b) => b.plan.categoryId == null).toList();
    final basis = overall.isNotEmpty ? [overall.first] : monthly;
    final codes = basis.map((b) => b.plan.currencyCode).toSet();
    if (codes.length != 1) return const SizedBox.shrink();
    final cur = Currency.byCode(codes.first);
    final limit = basis.fold<int>(0, (a, b) => a + b.plan.limitMinor);
    final spent = basis.fold<int>(0, (a, b) => a + b.spent);
    final status = statusFor(spent, limit, th);
    final t = Theme.of(context).textTheme;
    return ClayCard(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Row(
        children: [
          ProgressRing(
            value: spent / limit,
            color: statusColor(status),
            size: 96,
            stroke: 10,
            child: Text(
              '${(spent * 100 / limit).round()}%',
              style: t.titleMedium,
            ),
          ),
          const SizedBox(width: AppSpacing.xl),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('This month', style: t.bodySmall),
                MoneyText(
                  Money(limit - spent, cur),
                  hidden: hidden,
                  style: t.headlineMedium,
                ),
                Text(
                  'left of ${hidden ? '••••' : Money(limit, cur).format()}',
                  style: t.bodySmall,
                ),
                Text(
                  'Spent ${hidden ? '••••' : Money(spent, cur).format()}',
                  style: t.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Alerts extends StatelessWidget {
  const _Alerts({required this.list, required this.th, required this.cats});
  final List<BudgetProgress> list;
  final BudgetThresholds th;
  final Map<String, Category> cats;

  @override
  Widget build(BuildContext context) {
    final risky = [
      for (final b in list)
        if (b.plan.alertsEnabled &&
            statusFor(b.spent, b.plan.limitMinor, th).index >=
                BudgetStatus.caution.index)
          b,
    ];
    if (risky.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Column(
        children: [
          for (final b in risky)
            Card(
              child: ListTile(
                dense: true,
                leading: Icon(
                  Icons.warning_amber_rounded,
                  color: statusColor(statusFor(b.spent, b.plan.limitMinor, th)),
                ),
                title: Text(budgetTitle(b.plan, cats)),
                subtitle: Text(
                  '${statusFor(b.spent, b.plan.limitMinor, th).label}: '
                  '${(b.ratio * 100).round()}% of the limit used',
                ),
                onTap: () => context.push('/budgets/${b.plan.id}'),
              ),
            ),
        ],
      ),
    );
  }
}

class _BudgetCard extends StatelessWidget {
  const _BudgetCard({
    required this.b,
    required this.th,
    required this.cats,
    required this.hidden,
  });
  final BudgetProgress b;
  final BudgetThresholds th;
  final Map<String, Category> cats;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cur = Currency.byCode(b.plan.currencyCode);
    final status = statusFor(b.spent, b.plan.limitMinor, th);
    final f = forecastFor(
      period: b.period,
      spent: b.spent,
      limit: b.plan.limitMinor,
      window: b.window,
      now: DateTime.now(),
    );
    final df = DateFormat.MMMd();
    return ClayCard(
      onTap: () => context.push('/budgets/${b.plan.id}'),
      semanticLabel: b.plan.name,
      child: Row(
        children: [
          Hero(
            tag: 'budget-${b.plan.id}',
            child: ProgressRing(
              semanticLabel: '${b.plan.name} budget',
              value: b.ratio,
              color: statusColor(status),
              child: Text('${(b.ratio * 100).round()}%', style: t.bodySmall),
            ),
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  budgetTitle(b.plan, cats),
                  style: t.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '${b.period.label} · ${df.format(b.window.from)} – ${df.format(b.window.to)}',
                  style: t.bodySmall,
                ),
                const SizedBox(height: 2),
                Text(
                  hidden
                      ? status.label
                      : '${Money(b.spent, cur).format()} of ${Money(b.plan.limitMinor, cur).format()} · ${status.label}',
                  style: t.bodySmall?.copyWith(color: statusColor(status)),
                ),
                if (f != null && f.willExceed)
                  Text(
                    'On pace to exceed (estimate)',
                    style: t.bodySmall?.copyWith(
                      color: statusColor(BudgetStatus.critical),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
