import 'package:flutter/material.dart';

import '../../../core/utils/app_dates.dart';
import '../../../design_system/glass/glass_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/utils/dialogs.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../../design_system/components/empty_state.dart';
import '../../categories/data/category_repository.dart';
import '../../savings_goals/data/goal_repository.dart';
import '../data/automation_service.dart';
import '../domain/automation_rules.dart';

class AutomationScreen extends ConsumerWidget {
  const AutomationScreen({super.key});

  String _describe(SavingsRule r, Currency cur, Map<String, Category> cats) {
    final pct =
        '${(r.percentBp / 100).toStringAsFixed(r.percentBp % 100 == 0 ? 0 : 2)}%';
    final cat = r.incomeCategoryId == null
        ? ''
        : ' (${cats[r.incomeCategoryId]?.name ?? 'category'} only)';
    return switch (r.type) {
      RuleType.percentIncome => '$pct of each income$cat',
      RuleType.fixedOnIncome =>
        '${Money(r.valueMinor, cur).format()} after each income$cat',
      RuleType.roundUp =>
        'Round expenses up to the next ${Money(r.valueMinor, cur).format()}',
      RuleType.monthlySurplus => '$pct of each finished month’s surplus',
      _ => r.type,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules =
        ref.watch(savingsRulesProvider).value ?? const <SavingsRule>[];
    final allocs =
        ref.watch(ruleAllocationsProvider).value ?? const <RuleAllocation>[];
    final goals = {
      for (final g in ref.watch(goalsProvider).value ?? const <GoalWithSaved>[])
        g.goal.id: g,
    };
    final cats = {
      for (final c in ref.watch(allCategoriesProvider).value ?? <Category>[])
        c.id: c,
    };
    final svc = ref.read(automationServiceProvider);
    final t = Theme.of(context).textTheme;
    final pending = allocs.where((a) => a.status == 'pending').toList();
    final history = allocs.where((a) => a.status != 'pending').toList();
    final df = AppDates.date().add_jm();

    return Scaffold(
      appBar: AppBar(title: const Text('Automatic savings')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: goals.isEmpty
            ? () => ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Create a savings goal first.')),
              )
            : () => _addRule(context, ref, goals.values.toList(), cats),
        icon: const Icon(Icons.add),
        label: const Text('Add rule'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          100,
        ),
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: Text(
                'Rules set money aside inside Expenso for a goal. They never move '
                'real money at a bank, and they are not income or spending. '
                'Rules apply only to activity after you create them.',
              ),
            ),
          ),
          if (pending.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            Text('Waiting for your approval', style: t.titleMedium),
            for (final a in pending)
              Card(
                child: ListTile(
                  title: Text(
                    '${Money(a.amountMinor, goals[a.goalId]?.currency ?? Currency.lkr).format()} '
                    'to ${goals[a.goalId]?.goal.name ?? 'goal'}',
                  ),
                  subtitle: Text(df.format(a.createdAt)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Dismiss',
                        icon: const Icon(Icons.close),
                        onPressed: () => svc.dismiss(a.id),
                      ),
                      IconButton(
                        tooltip: 'Approve',
                        icon: const Icon(Icons.check, color: AppColors.success),
                        onPressed: () => svc.approve(a.id),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Text('Rules', style: t.titleMedium),
          if (rules.isEmpty)
            const SizedBox(
              height: 200,
              child: EmptyState(
                icon: Icons.auto_mode,
                title: 'No rules yet',
                message:
                    'Add a rule to set money aside for a goal automatically.',
              ),
            ),
          for (final r in rules)
            SwitchListTile(
              title: Text(goals[r.goalId]?.goal.name ?? 'Goal'),
              subtitle: Text(
                '${_describe(r, goals[r.goalId]?.currency ?? Currency.lkr, cats)}'
                '${r.requireApproval ? ' · asks first' : ' · automatic'}',
              ),
              value: r.enabled,
              onChanged: (v) => svc.setEnabled(r.id, v),
            ),
          if (history.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            Text('History', style: t.titleMedium),
            for (final a in history)
              ListTile(
                dense: true,
                leading: Icon(
                  a.status == 'applied'
                      ? Icons.check_circle_outline
                      : Icons.block,
                  color: a.status == 'applied' ? AppColors.success : null,
                ),
                title: Text(
                  '${Money(a.amountMinor, goals[a.goalId]?.currency ?? Currency.lkr).format()} '
                  '${a.status == 'applied' ? 'added to' : 'skipped for'} ${goals[a.goalId]?.goal.name ?? 'goal'}',
                ),
                subtitle: Text(df.format(a.createdAt)),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _addRule(
    BuildContext context,
    WidgetRef ref,
    List<GoalWithSaved> goals,
    Map<String, Category> cats,
  ) async {
    var goal = goals.first;
    var type = RuleType.percentIncome;
    var approval = true;
    String? incomeCat;
    final value = TextEditingController();
    String? error;
    final svc = ref.read(automationServiceProvider);
    final incomeCats = cats.values
        .where((c) => c.kind == 'income' && !c.isArchived)
        .toList();
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) {
          final percent =
              type == RuleType.percentIncome || type == RuleType.monthlySurplus;
          final onIncome =
              type == RuleType.percentIncome || type == RuleType.fixedOnIncome;
          return GlassAlertDialog(
            title: const Text('New savings rule'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<GoalWithSaved>(
                    isExpanded: true,
                    initialValue: goal,
                    decoration: const InputDecoration(labelText: 'Goal'),
                    items: [
                      for (final g in goals)
                        DropdownMenuItem(value: g, child: Text(g.goal.name)),
                    ],
                    onChanged: (v) => setState(() => goal = v!),
                  ),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: type,
                    decoration: const InputDecoration(labelText: 'Rule'),
                    items: [
                      for (final e in RuleType.labels.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) => setState(() {
                      type = v!;
                      value.clear();
                    }),
                  ),
                  TextField(
                    controller: value,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: percent
                          ? 'Percentage (%)'
                          : type == RuleType.roundUp
                          ? 'Round up to nearest (${goal.currency.code})'
                          : 'Amount (${goal.currency.code})',
                      errorText: error,
                    ),
                  ),
                  if (onIncome && incomeCats.isNotEmpty)
                    DropdownButtonFormField<String?>(
                      isExpanded: true,
                      initialValue: incomeCat,
                      decoration: const InputDecoration(
                        labelText: 'Only for income category',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Any income'),
                        ),
                        for (final ic in incomeCats)
                          DropdownMenuItem(value: ic.id, child: Text(ic.name)),
                      ],
                      onChanged: (v) => setState(() => incomeCat = v),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Ask me before saving'),
                    value: approval,
                    onChanged: (v) => setState(() => approval = v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () async {
                  try {
                    final input = value.text.trim();
                    if (percent) {
                      final bp =
                          (double.tryParse(input.replaceAll(',', '')) ?? 0) *
                          100;
                      await svc.addRule(
                        goalId: goal.goal.id,
                        type: type,
                        percentBp: bp.round(),
                        incomeCategoryId: onIncome ? incomeCat : null,
                        requireApproval: approval,
                      );
                    } else {
                      await svc.addRule(
                        goalId: goal.goal.id,
                        type: type,
                        valueMinor: Money.parse(
                          input,
                          goal.currency,
                        ).minorUnits,
                        incomeCategoryId: onIncome ? incomeCat : null,
                        requireApproval: approval,
                      );
                    }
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
          );
        },
      ),
    );
    disposeAfterDialog([value]);
  }
}
