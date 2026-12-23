import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../accounts/data/account_repository.dart';
import '../../categories/data/category_repository.dart';
import '../data/recurring_service.dart';
import '../domain/recurrence.dart';
import '../../../design_system/components/brand_loader.dart';

class RecurringFormScreen extends ConsumerStatefulWidget {
  const RecurringFormScreen({super.key, this.ruleId});
  final String? ruleId;
  @override
  ConsumerState<RecurringFormScreen> createState() => _RecurringFormState();
}

class _RecurringFormState extends ConsumerState<RecurringFormScreen> {
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _merchant = TextEditingController();
  final _days = TextEditingController(text: '14');
  String _type = 'expense';
  Frequency _freq = Frequency.monthly;
  DateTime _start = DateTime.now();
  DateTime? _end;
  String? _accountId;
  String? _categoryId;
  bool _auto = false;
  bool _loaded = false;
  Currency? _currency;
  String? _error;

  bool get _editing => widget.ruleId != null;

  @override
  void dispose() {
    for (final c in [_name, _amount, _merchant, _days]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(Currency cur) async {
    try {
      final amount = Money.parse(_amount.text, cur).minorUnits;
      final svc = ref.read(recurringServiceProvider);
      final days = int.tryParse(_days.text.trim());
      if (_accountId == null || _categoryId == null) {
        throw const FinanceException('Choose an account and a category.');
      }
      if (_editing) {
        await svc.update(
          widget.ruleId!,
          name: _name.text,
          amountMinor: amount,
          accountId: _accountId!,
          categoryId: _categoryId!,
          frequency: _freq,
          customDays: days,
          startDate: _start,
          endDate: _end,
          merchant: _merchant.text,
          autoPost: _auto,
        );
      } else {
        await svc.create(
          type: _type,
          name: _name.text,
          amountMinor: amount,
          accountId: _accountId!,
          categoryId: _categoryId!,
          frequency: _freq,
          customDays: days,
          startDate: _start,
          endDate: _end,
          merchant: _merchant.text,
          autoPost: _auto,
        );
      }
      if (mounted) context.pop();
    } on FinanceException catch (e) {
      setState(() => _error = e.message);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<DateTime?> _pick(DateTime initial) => showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2000),
    lastDate: DateTime(DateTime.now().year + 20),
  );

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider).value ?? const [];
    if (_editing && !_loaded) {
      final r = ref.watch(recurringRuleProvider(widget.ruleId!)).value;
      if (r == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(child: BrandLoader()),
        );
      }
      _loaded = true;
      _type = r.type;
      _currency = Currency.byCode(r.currencyCode);
      _name.text = r.name;
      _amount.text = Money(r.amountMinor, _currency!).toDecimalString();
      _merchant.text = r.merchant ?? '';
      _freq = Frequency.parse(r.frequency);
      if (r.customDays != null) _days.text = '${r.customDays}';
      _start = r.startDate;
      _end = r.endDate;
      _accountId = r.accountId;
      _categoryId = r.categoryId;
      _auto = r.autoPost;
    }
    _accountId ??= accounts.isEmpty ? null : accounts.first.account.id;
    final acct = accounts.where((a) => a.account.id == _accountId).firstOrNull;
    final Currency cur = acct?.currency ?? _currency ?? Currency.lkr;
    final cats = ref
        .watch(categoriesProvider)
        .where((c) => c.kind == _type)
        .toList();
    final df = AppDates.date();
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit rule' : 'New recurring rule'),
      ),
      body: accounts.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Create an account first.'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'expense', label: Text('Expense')),
                    ButtonSegment(value: 'income', label: Text('Income')),
                  ],
                  selected: {_type},
                  onSelectionChanged: _editing
                      ? null
                      : (s) => setState(() {
                          _type = s.first;
                          _categoryId = null;
                        }),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    hintText: 'e.g. Salary, Rent',
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Amount (${cur.code})',
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _accountId,
                  decoration: const InputDecoration(labelText: 'Account'),
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(
                        value: a.account.id,
                        child: Text(a.account.name),
                      ),
                  ],
                  onChanged: (v) => setState(() => _accountId = v),
                ),
                const SizedBox(height: AppSpacing.md),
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
                        child: Text(
                          ref.watch(categoryTreeProvider).label(c.id),
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _categoryId = v),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _merchant,
                  decoration: const InputDecoration(
                    labelText: 'Payee / source (optional)',
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<Frequency>(
                  isExpanded: true,
                  initialValue: _freq,
                  decoration: const InputDecoration(labelText: 'Repeats'),
                  items: [
                    for (final f in Frequency.values)
                      DropdownMenuItem(value: f, child: Text(f.label)),
                  ],
                  onChanged: (v) => setState(() => _freq = v!),
                ),
                if (_freq == Frequency.custom) ...[
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _days,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Every how many days?',
                    ),
                  ),
                ],
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event),
                  title: const Text('Starts'),
                  subtitle: Text(df.format(_start)),
                  onTap: () async {
                    final d = await _pick(_start);
                    if (d != null) setState(() => _start = d);
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_busy),
                  title: const Text('Ends'),
                  subtitle: Text(_end == null ? 'Never' : df.format(_end!)),
                  trailing: _end == null
                      ? null
                      : IconButton(
                          tooltip: 'Remove end date',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _end = null),
                        ),
                  onTap: () async {
                    final d = await _pick(_end ?? _start);
                    if (d != null) setState(() => _end = d);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Post automatically'),
                  subtitle: const Text(
                    'Off: you confirm each occurrence first. Missed dates are caught up when the app opens.',
                  ),
                  value: _auto,
                  onChanged: (v) => setState(() => _auto = v),
                ),
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                const SizedBox(height: AppSpacing.lg),
                FilledButton(
                  onPressed: () => _save(cur),
                  child: const Text('Save'),
                ),
              ],
            ),
    );
  }
}
