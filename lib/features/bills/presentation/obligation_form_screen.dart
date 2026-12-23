import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../accounts/data/account_repository.dart';
import '../../categories/data/category_repository.dart';
import '../../profile/data/primary_currency.dart';
import '../../recurring_transactions/domain/recurrence.dart';
import '../../subscriptions/data/subscription_repository.dart';
import '../data/bill_repository.dart';
import '../data/payment_recorder.dart';
import '../../../design_system/components/brand_loader.dart';

/// One form for both bills and subscriptions (they share almost every field).
/// Bills may be one-off; subscriptions always have a billing cycle.
class ObligationFormScreen extends ConsumerStatefulWidget {
  const ObligationFormScreen({super.key, required this.kind, this.id});
  final String kind; // ObligationKind.bill | subscription
  final String? id;

  @override
  ConsumerState<ObligationFormScreen> createState() => _ObligationFormState();
}

class _ObligationFormState extends ConsumerState<ObligationFormScreen> {
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _customDays = TextEditingController(text: '30');
  final _reminder = TextEditingController(text: '3');
  final _notes = TextEditingController();
  Frequency? _freq;
  DateTime _date = DateTime.now();
  String? _accountId;
  String? _categoryId;
  Currency? _currency;
  bool _loaded = false;
  String? _error;

  bool get _isBill => widget.kind == ObligationKind.bill;
  bool get _editing => widget.id != null;

  @override
  void initState() {
    super.initState();
    _freq = _isBill ? null : Frequency.monthly;
  }

  @override
  void dispose() {
    for (final c in [_name, _amount, _customDays, _reminder, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill({
    required String name,
    required int amount,
    required String currency,
    required Frequency? freq,
    int? customDays,
    required DateTime date,
    String? accountId,
    String? categoryId,
    required int reminder,
    String? notes,
  }) {
    if (_loaded) return;
    _loaded = true;
    _currency = Currency.byCode(currency);
    _name.text = name;
    _amount.text = Money(amount, _currency!).toDecimalString();
    _freq = freq;
    if (customDays != null) _customDays.text = '$customDays';
    _date = date;
    _accountId = accountId;
    _categoryId = categoryId;
    _reminder.text = '$reminder';
    _notes.text = notes ?? '';
  }

  Future<void> _save(Currency cur) async {
    try {
      final amount = Money.parse(_amount.text, cur).minorUnits;
      final reminder = int.tryParse(_reminder.text.trim()) ?? 3;
      final days = int.tryParse(_customDays.text.trim());
      if (_isBill) {
        final repo = ref.read(billRepositoryProvider);
        if (_editing) {
          await repo.update(
            widget.id!,
            name: _name.text,
            amountMinor: amount,
            dueDate: _date,
            recurrence: _freq,
            customDays: days,
            accountId: _accountId,
            categoryId: _categoryId,
            reminderDays: reminder,
            notes: _notes.text,
          );
        } else {
          await repo.create(
            name: _name.text,
            amountMinor: amount,
            currencyCode: cur.code,
            dueDate: _date,
            recurrence: _freq,
            customDays: days,
            accountId: _accountId,
            categoryId: _categoryId,
            reminderDays: reminder,
            notes: _notes.text,
          );
        }
      } else {
        final repo = ref.read(subscriptionRepositoryProvider);
        if (_editing) {
          await repo.update(
            widget.id!,
            name: _name.text,
            amountMinor: amount,
            cycle: _freq!,
            customDays: days,
            nextRenewal: _date,
            accountId: _accountId,
            categoryId: _categoryId,
            reminderDays: reminder,
            notes: _notes.text,
          );
        } else {
          await repo.create(
            name: _name.text,
            amountMinor: amount,
            currencyCode: cur.code,
            cycle: _freq!,
            customDays: days,
            nextRenewal: _date,
            accountId: _accountId,
            categoryId: _categoryId,
            reminderDays: reminder,
            notes: _notes.text,
          );
        }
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
      if (_isBill) {
        final b = ref.watch(billProvider(widget.id!)).value;
        if (b == null) return _loading();
        _fill(
          name: b.name,
          amount: b.amountMinor,
          currency: b.currencyCode,
          freq: b.recurrence == 'none' ? null : Frequency.parse(b.recurrence),
          customDays: b.customDays,
          date: b.nextDue ?? DateTime.now(),
          accountId: b.accountId,
          categoryId: b.categoryId,
          reminder: b.reminderDays,
          notes: b.notes,
        );
      } else {
        final s = ref.watch(subscriptionProvider(widget.id!)).value;
        if (s == null) return _loading();
        _fill(
          name: s.name,
          amount: s.amountMinor,
          currency: s.currencyCode,
          freq: Frequency.parse(s.cycle),
          customDays: s.customDays,
          date: s.nextRenewal,
          accountId: s.accountId,
          categoryId: s.categoryId,
          reminder: s.reminderDays,
          notes: s.notes,
        );
      }
    }
    final Currency cur = _currency ?? ref.watch(primaryCurrencyProvider);
    final accounts = (ref.watch(accountsProvider).value ?? const [])
        .where((a) => a.account.currencyCode == cur.code)
        .toList();
    final cats = ref
        .watch(categoriesProvider)
        .where((c) => c.kind == 'expense')
        .toList();
    final freqOptions = [
      if (_isBill) null,
      ...Frequency.values.where((f) => f != Frequency.daily),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${_editing ? 'Edit' : 'New'} ${_isBill ? 'bill' : 'subscription'}',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: _isBill ? 'Bill name' : 'Service name',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (!_editing) ...[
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
            const SizedBox(height: AppSpacing.md),
          ],
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Amount (${cur.code})'),
          ),
          const SizedBox(height: AppSpacing.md),
          DropdownButtonFormField<Frequency?>(
            isExpanded: true,
            initialValue: _freq,
            decoration: InputDecoration(
              labelText: _isBill ? 'Repeats' : 'Billing cycle',
            ),
            items: [
              for (final f in freqOptions)
                DropdownMenuItem(
                  value: f,
                  child: Text(f?.label ?? 'One-off (does not repeat)'),
                ),
            ],
            onChanged: (v) => setState(() => _freq = v),
          ),
          if (_freq == Frequency.custom) ...[
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _customDays,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Every how many days?',
              ),
            ),
          ],
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: Text(_isBill ? 'Due date' : 'Next renewal'),
            subtitle: Text(AppDates.weekdayDate().format(_date)),
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: DateTime(2000),
                lastDate: DateTime(DateTime.now().year + 10),
              );
              if (d != null) setState(() => _date = d);
            },
          ),
          DropdownButtonFormField<String?>(
            isExpanded: true,
            initialValue: accounts.any((a) => a.account.id == _accountId)
                ? _accountId
                : null,
            decoration: const InputDecoration(
              labelText: 'Pay from account (optional)',
              helperText:
                  'When set, marking it paid records an expense in this account.',
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('Not tracked'),
              ),
              for (final a in accounts)
                DropdownMenuItem(
                  value: a.account.id,
                  child: Text(a.account.name),
                ),
            ],
            onChanged: (v) => setState(() => _accountId = v),
          ),
          const SizedBox(height: AppSpacing.md),
          DropdownButtonFormField<String?>(
            isExpanded: true,
            initialValue: cats.any((c) => c.id == _categoryId)
                ? _categoryId
                : null,
            decoration: const InputDecoration(labelText: 'Category'),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('Bills & Utilities (default)'),
              ),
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
            controller: _reminder,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Remind me this many days before',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _notes,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Notes'),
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

  Widget _loading() => Scaffold(
    appBar: AppBar(),
    body: const Center(child: BrandLoader()),
  );
}
