import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../profile/data/primary_currency.dart';
import '../data/account_repository.dart';
import '../../../design_system/components/brand_loader.dart';

/// Create ([accountId] null) or edit an account. Currency is fixed after
/// creation; the opening balance changes only through the audited dialog on
/// the account detail screen.
class AccountFormScreen extends ConsumerStatefulWidget {
  const AccountFormScreen({super.key, this.accountId});
  final String? accountId;
  @override
  ConsumerState<AccountFormScreen> createState() => _AccountFormScreenState();
}

class _AccountFormScreenState extends ConsumerState<AccountFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _institution = TextEditingController();
  final _opening = TextEditingController(text: '0');
  String _type = 'cash';
  Currency? _currency;
  bool _liability = false;
  bool _includeInTotals = true;
  bool _loaded = false;
  String? _error;

  bool get _editing => widget.accountId != null;

  @override
  void dispose() {
    _name.dispose();
    _institution.dispose();
    _opening.dispose();
    super.dispose();
  }

  void _loadExisting(AccountWithBalance a) {
    if (_loaded) return;
    _loaded = true;
    _name.text = a.account.name;
    _institution.text = a.account.institution ?? '';
    _type = a.account.type;
    _currency = a.currency;
    _liability = a.account.isLiability;
    _includeInTotals = a.account.includeInTotals;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final repo = ref.read(accountRepositoryProvider);
    final inst = _institution.text.trim();
    try {
      if (_editing) {
        await repo.update(
          widget.accountId!,
          name: _name.text,
          type: _type,
          institution: inst.isEmpty ? null : inst,
          isLiability: _liability,
          includeInTotals: _includeInTotals,
        );
      } else {
        final Currency currency =
            _currency ?? ref.read(primaryCurrencyProvider);
        await repo.create(
          name: _name.text,
          type: _type,
          currency: currency,
          openingBalanceMinor: Money.parse(_opening.text, currency).minorUnits,
          institution: inst.isEmpty ? null : inst,
          isLiability: _liability,
          includeInTotals: _includeInTotals,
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
      final a = ref.watch(accountProvider(widget.accountId!)).value;
      if (a == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(child: BrandLoader()),
        );
      }
      _loadExisting(a);
    }
    final Currency currency = _currency ?? ref.watch(primaryCurrencyProvider);
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit account' : 'New account')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Account name'),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Enter a name' : null,
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Type'),
              items: [
                for (final e in AccountType.all.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() {
                _type = v!;
                if (!_editing) _liability = AccountType.isLiabilityByDefault(v);
              }),
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _institution,
              decoration: const InputDecoration(
                labelText: 'Institution (optional)',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<Currency>(
              isExpanded: true,
              initialValue: currency,
              decoration: InputDecoration(
                labelText: 'Currency',
                helperText: _editing
                    ? 'Cannot be changed after creation'
                    : null,
              ),
              items: [
                for (final c in Currency.supported)
                  DropdownMenuItem(value: c, child: Text(c.code)),
              ],
              onChanged: _editing ? null : (v) => setState(() => _currency = v),
            ),
            if (!_editing) ...[
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _opening,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Opening balance (${currency.code})',
                  helperText: _liability
                      ? 'Enter a negative number for money you owe'
                      : null,
                ),
                validator: (v) {
                  try {
                    Money.parse(v ?? '', currency);
                    return null;
                  } on FormatException catch (e) {
                    return e.message;
                  }
                },
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Liability'),
              subtitle: const Text(
                'Counts against net worth (e.g. credit card)',
              ),
              value: _liability,
              onChanged: (v) => setState(() => _liability = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Include in totals'),
              value: _includeInTotals,
              onChanged: (v) => setState(() => _includeInTotals = v),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            FilledButton(onPressed: _save, child: const Text('Save')),
          ],
        ),
      ),
    );
  }
}
