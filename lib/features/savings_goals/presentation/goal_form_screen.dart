import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../../design_system/components/category_icon.dart';
import '../../accounts/data/account_repository.dart';
import '../../profile/data/primary_currency.dart';
import '../data/goal_repository.dart';
import '../../../design_system/components/brand_loader.dart';

const _goalIcons = [
  'other',
  'home',
  'transport',
  'education',
  'travel',
  'health',
  'phone',
  'shopping',
  'gift',
];

class GoalFormScreen extends ConsumerStatefulWidget {
  const GoalFormScreen({super.key, this.goalId});
  final String? goalId;
  @override
  ConsumerState<GoalFormScreen> createState() => _GoalFormScreenState();
}

class _GoalFormScreenState extends ConsumerState<GoalFormScreen> {
  final _name = TextEditingController();
  final _target = TextEditingController();
  DateTime? _deadline;
  String? _accountId;
  String _icon = 'other';
  Currency? _currency;
  bool _loaded = false;
  String? _error;

  bool get _editing => widget.goalId != null;

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    super.dispose();
  }

  void _load(GoalWithSaved g) {
    if (_loaded) return;
    _loaded = true;
    _name.text = g.goal.name;
    _currency = g.currency;
    _target.text = g.target.toDecimalString();
    _deadline = g.goal.deadline;
    _accountId = g.goal.accountId;
    _icon = g.goal.iconKey;
  }

  Future<void> _save(Currency cur) async {
    try {
      final target = Money.parse(_target.text, cur).minorUnits;
      final repo = ref.read(goalRepositoryProvider);
      if (_editing) {
        await repo.update(
          widget.goalId!,
          name: _name.text,
          targetMinor: target,
          deadline: _deadline,
          accountId: _accountId,
          iconKey: _icon,
        );
      } else {
        await repo.create(
          name: _name.text,
          targetMinor: target,
          currencyCode: cur.code,
          deadline: _deadline,
          accountId: _accountId,
          iconKey: _icon,
        );
      }
      if (mounted) context.pop();
    } on FinanceException catch (e) {
      setState(() => _error = e.message);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_editing) {
      final g = ref.watch(goalProvider(widget.goalId!)).value;
      if (g == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(child: BrandLoader()),
        );
      }
      _load(g);
    }
    final Currency cur = _currency ?? ref.watch(primaryCurrencyProvider);
    final accounts = (ref.watch(accountsProvider).value ?? const [])
        .where((a) => a.account.currencyCode == cur.code)
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit goal' : 'New goal')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Goal name',
              hintText: 'e.g. Emergency fund',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (!_editing)
            DropdownButtonFormField<Currency>(
              isExpanded: true,
              initialValue: cur,
              decoration: const InputDecoration(labelText: 'Currency'),
              items: [
                for (final c in Currency.supported)
                  DropdownMenuItem(value: c, child: Text(c.code)),
              ],
              onChanged: (v) => setState(() {
                _currency = v;
                _accountId = null;
              }),
            ),
          if (!_editing) const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _target,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Target amount (${cur.code})',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: Text(
              _deadline == null
                  ? 'No deadline'
                  : AppDates.date().format(_deadline!),
            ),
            trailing: _deadline == null
                ? null
                : IconButton(
                    tooltip: 'Remove deadline',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _deadline = null),
                  ),
            onTap: () async {
              final now = DateTime.now();
              final d = await showDatePicker(
                context: context,
                initialDate: _deadline ?? now.add(const Duration(days: 180)),
                firstDate: now,
                lastDate: DateTime(now.year + 30),
              );
              if (d != null) setState(() => _deadline = d);
            },
          ),
          DropdownButtonFormField<String?>(
            isExpanded: true,
            initialValue: accounts.any((a) => a.account.id == _accountId)
                ? _accountId
                : null,
            decoration: const InputDecoration(
              labelText: 'Funding account (optional)',
              helperText:
                  'Money is set aside in this account; balances do not change.',
            ),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('None')),
              for (final a in accounts)
                DropdownMenuItem(
                  value: a.account.id,
                  child: Text(a.account.name),
                ),
            ],
            onChanged: (v) => setState(() => _accountId = v),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              for (final k in _goalIcons)
                ChoiceChip(
                  label: Icon(categoryIconFor(k), size: 20),
                  selected: _icon == k,
                  onSelected: (_) => setState(() => _icon = k),
                ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton(onPressed: () => _save(cur), child: const Text('Save')),
        ],
      ),
    );
  }
}
