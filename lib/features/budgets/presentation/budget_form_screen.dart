import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../categories/data/category_repository.dart';
import '../../profile/data/primary_currency.dart';
import '../data/budget_repository.dart';
import '../domain/budget_calculations.dart';
import '../../../design_system/components/brand_loader.dart';

class BudgetFormScreen extends ConsumerStatefulWidget {
  const BudgetFormScreen({super.key, this.budgetId});
  final String? budgetId;
  @override
  ConsumerState<BudgetFormScreen> createState() => _BudgetFormScreenState();
}

class _BudgetFormScreenState extends ConsumerState<BudgetFormScreen> {
  final _name = TextEditingController();
  final _limit = TextEditingController();
  BudgetPeriod _period = BudgetPeriod.monthly;
  String? _categoryId; // null = overall
  bool _byCategory = false;
  bool _alerts = true;
  DateTime? _start;
  DateTime? _end;
  BudgetPlan? _existing;
  bool _loaded = false;
  String? _error;

  bool get _editing => widget.budgetId != null;

  @override
  void dispose() {
    _name.dispose();
    _limit.dispose();
    super.dispose();
  }

  void _load(BudgetPlan p) {
    if (_loaded) return;
    _loaded = true;
    _existing = p;
    _name.text = p.name;
    _period = BudgetPeriod.parse(p.period);
    _categoryId = p.categoryId;
    _byCategory = p.categoryId != null;
    _alerts = p.alertsEnabled;
    _start = p.startDate;
    _end = p.endDate;
    _limit.text = Money(
      p.limitMinor,
      Currency.byCode(p.currencyCode),
    ).toDecimalString();
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
      initialDateRange: _start == null || _end == null
          ? null
          : DateTimeRange(start: _start!, end: _end!),
    );
    if (r != null) {
      setState(() {
        _start = r.start;
        _end = r.end;
      });
    }
  }

  Future<void> _save(Currency cur) async {
    try {
      final limit = Money.parse(_limit.text, cur).minorUnits;
      final repo = ref.read(budgetRepositoryProvider);
      final category = _byCategory ? _categoryId : null;
      if (_byCategory && category == null) {
        throw const FinanceException('Choose a category.');
      }
      final name = _name.text.trim().isEmpty && category != null
          ? (ref.read(allCategoriesProvider).value ?? [])
                    .where((c) => c.id == category)
                    .map((c) => c.name)
                    .firstOrNull ??
                ''
          : _name.text;
      if (_editing) {
        await repo.update(
          widget.budgetId!,
          name: name,
          limitMinor: limit,
          period: _period,
          categoryId: category,
          start: _start,
          end: _end,
          alertsEnabled: _alerts,
        );
      } else {
        await repo.create(
          name: name,
          limitMinor: limit,
          currencyCode: cur.code,
          period: _period,
          categoryId: category,
          start: _start,
          end: _end,
          alertsEnabled: _alerts,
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
      final p = ref.watch(budgetPlanProvider(widget.budgetId!)).value;
      if (p == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(child: BrandLoader()),
        );
      }
      _load(p);
    }
    final Currency cur = _existing == null
        ? ref.watch(primaryCurrencyProvider)
        : Currency.byCode(_existing!.currencyCode);
    final cats = ref
        .watch(categoriesProvider)
        .where((c) => c.kind == 'expense')
        .toList();
    final df = AppDates.date();
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit budget' : 'New budget')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Overall')),
              ButtonSegment(value: true, label: Text('Category')),
            ],
            selected: {_byCategory},
            onSelectionChanged: (s) => setState(() => _byCategory = s.first),
          ),
          const SizedBox(height: AppSpacing.md),
          if (_byCategory)
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: cats.any((c) => c.id == _categoryId)
                  ? _categoryId
                  : null,
              decoration: const InputDecoration(labelText: 'Category'),
              items: [
                for (final c in cats)
                  DropdownMenuItem(
                    value: c.id,
                    child: Text(ref.watch(categoryTreeProvider).label(c.id)),
                  ),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _name,
            decoration: InputDecoration(
              labelText: _byCategory ? 'Name (optional)' : 'Name',
              hintText: _byCategory
                  ? 'Defaults to the category name'
                  : 'e.g. Monthly spending',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          DropdownButtonFormField<BudgetPeriod>(
            isExpanded: true,
            initialValue: _period,
            decoration: const InputDecoration(labelText: 'Period'),
            items: [
              for (final p in BudgetPeriod.values)
                DropdownMenuItem(value: p, child: Text(p.label)),
            ],
            onChanged: (v) => setState(() => _period = v!),
          ),
          if (_period == BudgetPeriod.custom) ...[
            const SizedBox(height: AppSpacing.md),
            OutlinedButton.icon(
              icon: const Icon(Icons.date_range),
              onPressed: _pickRange,
              label: Text(
                _start == null
                    ? 'Choose dates'
                    : '${df.format(_start!)} – ${df.format(_end!)}',
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _limit,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Limit (${cur.code})'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Alert me as I approach the limit'),
            value: _alerts,
            onChanged: (v) => setState(() => _alerts = v),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton(onPressed: () => _save(cur), child: const Text('Save')),
        ],
      ),
    );
  }
}
