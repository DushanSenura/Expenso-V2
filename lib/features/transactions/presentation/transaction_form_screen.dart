import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design_system/components/error_state.dart';
import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../../design_system/components/category_icon.dart';
import '../../../design_system/components/empty_state.dart';
import '../../accounts/data/account_repository.dart';
import '../../categories/data/category_repository.dart';
import '../../../core/services/receipt_store.dart';
import '../../settings/application/finance_settings.dart';
import '../../../core/utils/dialogs.dart';
import '../../../design_system/glass/glass_dialog.dart';
import '../data/template_repository.dart';
import '../../merchants/data/merchant_repository.dart';
import '../../tags/data/tag_repository.dart';
import '../data/transaction_repository.dart';
import 'receipt_widgets.dart';
import '../domain/transaction_input.dart';
import '../../../design_system/components/brand_loader.dart';

class _SplitRow {
  _SplitRow(this.categoryId, [String amount = '']) {
    amountCtl.text = amount;
  }
  String? categoryId;
  final amountCtl = TextEditingController();
}

/// Add or edit an expense, income or transfer. When [initial] is given the
/// form edits that transaction.
class TransactionFormScreen extends ConsumerStatefulWidget {
  const TransactionFormScreen({
    super.key,
    this.initial,
    this.initialType = TxType.expense,
    this.initialAccountId,
  });
  final TransactionDetail? initial;
  final String initialType;
  final String? initialAccountId;

  @override
  ConsumerState<TransactionFormScreen> createState() =>
      _TransactionFormScreenState();
}

class _TransactionFormScreenState extends ConsumerState<TransactionFormScreen> {
  final _amount = TextEditingController();
  final _received = TextEditingController();
  final _merchant = TextEditingController();
  final _merchantFocus = FocusNode();
  final _description = TextEditingController();
  final _notes = TextEditingController();
  final _tagInput = TextEditingController();
  final _splits = <_SplitRow>[];
  final _tags = <String>[];

  late String _type = widget.initialType;
  String? _accountId;
  String? _toAccountId;
  String? _categoryId;
  DateTime _date = DateTime.now();
  bool _split = false;
  bool _showMore = false;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.initial != null;

  /// A directory merchant can carry a default category; use it only when the
  /// user has not chosen one yet, and only if it fits this transaction type.
  Future<void> _applyMerchantDefault(String name) async {
    if (_categoryId != null || _split || _type == TxType.transfer) return;
    final defaults = await ref
        .read(merchantRepositoryProvider)
        .defaultCategories();
    final id = defaults[name.trim().toLowerCase()];
    if (id == null || !mounted || _categoryId != null) return;
    final fits = ref
        .read(categoriesProvider)
        .any((c) => c.id == id && c.kind == _type);
    if (fits) setState(() => _categoryId = id);
  }

  @override
  void initState() {
    super.initState();
    _merchantFocus.addListener(() {
      if (!_merchantFocus.hasFocus && _merchant.text.trim().isNotEmpty) {
        _applyMerchantDefault(_merchant.text);
      }
    });
    _accountId = widget.initialAccountId;
    final d = widget.initial;
    if (d != null) {
      final tx = d.tx;
      _type = tx.type;
      _accountId = tx.accountId;
      _toAccountId = tx.toAccountId;
      _categoryId = tx.categoryId;
      _date = tx.occurredAt;
      final cur = Currency.byCode(tx.currencyCode);
      _amount.text = Money(tx.amountMinor, cur).toDecimalString();
      if (tx.toAmountMinor != null) {
        // Destination currency is resolved in build(); store decimal later.
        _pendingReceivedMinor = tx.toAmountMinor;
      }
      _merchant.text = tx.merchant ?? '';
      _description.text = tx.description ?? '';
      _notes.text = tx.notes ?? '';
      _tags.addAll(d.tagNames);
      if (d.splits.isNotEmpty) {
        _split = true;
        for (final s in d.splits) {
          _splits.add(
            _SplitRow(
              s.categoryId,
              Money(s.amountMinor, cur).toDecimalString(),
            ),
          );
        }
      }
      _showMore = _notes.text.isNotEmpty || _tags.isNotEmpty;
      _receipt = tx.receiptFile;
      _originalReceipt = tx.receiptFile;
    }
  }

  int? _pendingReceivedMinor;

  // Receipt handling: images added in this session are removed again if the
  // form is abandoned, and the old image is removed only once a save succeeds.
  String? _receipt;
  String? _originalReceipt;
  final _newReceipts = <String>{};
  ReceiptStore? _store;
  bool _saved = false;

  Future<void> _attachReceipt() async {
    final ReceiptStore store =
        _store ?? await ref.read(receiptStoreProvider.future);
    _store = store;
    if (!mounted) return;
    final name = await pickAndStoreReceipt(context, store);
    if (name == null) return;
    _newReceipts.add(name);
    // Replacing an image added during this edit: drop the earlier one now.
    if (_receipt != null && _newReceipts.contains(_receipt)) {
      await store.delete(_receipt!);
      _newReceipts.remove(_receipt);
    }
    if (mounted) setState(() => _receipt = name);
  }

  Future<void> _removeReceipt() async {
    final current = _receipt;
    if (current != null && _newReceipts.contains(current)) {
      await _store?.delete(current);
      _newReceipts.remove(current);
    }
    if (mounted) setState(() => _receipt = null);
  }

  /// Called after a successful save.
  Future<void> _finishReceipts() async {
    final store = _store;
    if (store == null) return;
    for (final n in _newReceipts.where((n) => n != _receipt)) {
      await store.delete(n);
    }
    if (_originalReceipt != null && _originalReceipt != _receipt) {
      await store.delete(_originalReceipt!);
    }
  }

  @override
  void dispose() {
    if (!_saved) {
      final store = _store;
      if (store != null) {
        for (final n in _newReceipts) {
          store.delete(n);
        }
      }
    }
    for (final c in [
      _amount,
      _received,
      _merchant,
      _description,
      _notes,
      _tagInput,
    ]) {
      c.dispose();
    }
    for (final s in _splits) {
      s.amountCtl.dispose();
    }
    _merchantFocus.dispose();
    super.dispose();
  }

  void _setType(String t) => setState(() {
    _type = t;
    _categoryId = null;
    _split = false;
    _error = null;
  });

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_date),
    );
    if (!mounted) return;
    setState(
      () => _date = DateTime(
        d.year,
        d.month,
        d.day,
        t?.hour ?? _date.hour,
        t?.minute ?? _date.minute,
      ),
    );
  }

  void _addTag() {
    final v = _tagInput.text.trim();
    if (v.isEmpty) return;
    setState(() {
      if (!_tags.any((t) => t.toLowerCase() == v.toLowerCase())) _tags.add(v);
      _tagInput.clear();
    });
  }

  /// Pre-fills the form from a quick entry. Nothing is saved until the user
  /// presses Save.
  void _applyTemplate(
    TransactionTemplate t,
    List<AccountWithBalance> accounts,
  ) {
    final account = accounts
        .where((a) => a.account.id == t.accountId)
        .firstOrNull;
    setState(() {
      _error = null;
      _split = false;
      if (account != null) _accountId = account.account.id;
      _categoryId = t.categoryId;
      _merchant.text = t.merchant ?? '';
      _description.text = t.description ?? '';
      final cur =
          (account ??
                  accounts.firstWhere(
                    (a) => a.account.id == _accountId,
                    orElse: () => accounts.first,
                  ))
              .currency;
      _amount.text = (t.amountMinor != null && t.currencyCode == cur.code)
          ? Money(t.amountMinor!, cur).toDecimalString()
          : '';
    });
    HapticFeedback.selectionClick();
  }

  Future<void> _saveTemplate(List<AccountWithBalance> accounts) async {
    final nameCtl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (c) => GlassAlertDialog(
        title: const Text('Save as quick entry'),
        content: TextField(
          controller: nameCtl,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Name',
            hintText: 'e.g. Morning coffee',
            helperText:
                'Choosing it later fills this form; you still review and save.',
            helperMaxLines: 2,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, nameCtl.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    disposeAfterDialog([nameCtl]);
    if (name == null || !mounted) return;
    try {
      final account = accounts.firstWhere(
        (a) => a.account.id == _accountId,
        orElse: () => accounts.first,
      );
      int? amount;
      if (_amount.text.trim().isNotEmpty) {
        amount = Money.parse(_amount.text, account.currency).minorUnits;
      }
      await ref
          .read(templateRepositoryProvider)
          .add(
            name: name,
            type: _type,
            currencyCode: account.account.currencyCode,
            amountMinor: amount,
            accountId: account.account.id,
            categoryId: _split ? null : _categoryId,
            merchant: _merchant.text,
            description: _description.text,
          );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Quick entry saved.')));
      }
    } on FinanceException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _save(List<AccountWithBalance> accounts) async {
    // A second tap before the button rebuilds must not save twice.
    if (_saving) return;
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final from = accounts
          .firstWhere(
            (a) => a.account.id == _accountId,
            orElse: () => throw const FinanceException('Choose an account.'),
          )
          .account;
      final cur = Currency.byCode(from.currencyCode);
      if (_amount.text.trim().isEmpty) {
        throw const FinanceException('Enter an amount.');
      }
      final amount = Money.parse(_amount.text, cur).minorUnits;
      int? received;
      if (_type == TxType.transfer && _toAccountId != null) {
        final to = accounts
            .where((a) => a.account.id == _toAccountId)
            .firstOrNull;
        if (to != null && to.account.currencyCode != from.currencyCode) {
          if (_received.text.trim().isEmpty) {
            throw const FinanceException(
              'Enter the amount received for a cross-currency transfer.',
            );
          }
          received = Money.parse(_received.text, to.currency).minorUnits;
        }
      }
      var splits = <SplitInput>[];
      if (_split) {
        splits = [
          for (final s in _splits)
            SplitInput(
              s.categoryId ??
                  (throw const FinanceException(
                    'Choose a category for every split.',
                  )),
              Money.parse(s.amountCtl.text, cur).minorUnits,
            ),
        ];
      }
      final input = TransactionInput(
        type: _type,
        amountMinor: amount,
        currencyCode: cur.code,
        accountId: from.id,
        toAccountId: _type == TxType.transfer ? _toAccountId : null,
        toAmountMinor: received,
        categoryId: _type == TxType.transfer || _split ? null : _categoryId,
        merchant: _type == TxType.transfer ? null : _merchant.text,
        description: _description.text,
        notes: _notes.text,
        receiptFile: _receipt,
        occurredAt: _date,
        tags: _tags,
        splits: splits,
      );
      final repo = ref.read(transactionRepositoryProvider);
      if (_editing) {
        await repo.update(widget.initial!.tx.id, input);
        ref.invalidate(transactionDetailProvider(widget.initial!.tx.id));
      } else {
        await repo.add(input);
      }
      _saved = true;
      await _finishReceipts();
      unawaited(HapticFeedback.mediumImpact());
      if (!mounted) return;
      ref.invalidate(merchantSuggestionsProvider);
      context.pop();
    } on FinanceException catch (e) {
      setState(() => _error = e.message);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(accountsProvider);
    final cats = ref.watch(categoriesProvider);
    final tree = ref.watch(categoryTreeProvider);
    final t = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit transaction' : 'New transaction'),
      ),
      body: accountsAsync.when(
        loading: () => const Center(child: BrandLoader()),
        error: (_, _) => ErrorState(
          what: 'accounts',
          onRetry: () => ref.invalidate(accountsProvider),
        ),
        data: (accounts) {
          if (accounts.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const EmptyState(
                    icon: Icons.account_balance_wallet_outlined,
                    title: 'Create an account first',
                    message: 'Transactions belong to an account.',
                  ),
                  FilledButton(
                    onPressed: () => context.push('/accounts/new'),
                    child: const Text('Add account'),
                  ),
                ],
              ),
            );
          }
          final preferred = ref.read(defaultAccountIdProvider);
          _accountId ??= accounts.any((a) => a.account.id == preferred)
              ? preferred
              : accounts.first.account.id;
          final from = accounts.firstWhere(
            (a) => a.account.id == _accountId,
            orElse: () => accounts.first,
          );
          final cur = from.currency;
          final to = accounts
              .where((a) => a.account.id == _toAccountId)
              .firstOrNull;
          final cross =
              _type == TxType.transfer &&
              to != null &&
              to.account.currencyCode != from.account.currencyCode;
          if (cross && _pendingReceivedMinor != null) {
            _received.text = Money(
              _pendingReceivedMinor!,
              to.currency,
            ).toDecimalString();
            _pendingReceivedMinor = null;
          }
          final kindCats = cats.where((c) => c.kind == _type).toList();
          final accent = switch (_type) {
            TxType.income => AppColors.income,
            TxType.expense => AppColors.expense,
            _ => AppColors.transfer,
          };

          return ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              if (!_editing && _type != TxType.transfer)
                _QuickEntries(
                  type: _type,
                  onPick: (t) => _applyTemplate(t, accounts),
                ),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: TxType.expense, label: Text('Expense')),
                  ButtonSegment(value: TxType.income, label: Text('Income')),
                  ButtonSegment(
                    value: TxType.transfer,
                    label: Text('Transfer'),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: _editing ? null : (s) => _setType(s.first),
              ),
              const SizedBox(height: AppSpacing.lg),
              TextField(
                controller: _amount,
                autofocus: !_editing,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textAlign: TextAlign.center,
                style: t.displayLarge?.copyWith(color: accent),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: InputDecoration(
                  prefixText: '${cur.code} ',
                  hintText: '0',
                  border: InputBorder.none,
                ),
              ),
              const Divider(),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: from.account.id,
                decoration: InputDecoration(
                  labelText: _type == TxType.transfer
                      ? 'From account'
                      : 'Account',
                ),
                items: [
                  for (final a in accounts)
                    DropdownMenuItem(
                      value: a.account.id,
                      child: Text('${a.account.name} (${a.balance.format()})'),
                    ),
                ],
                onChanged: (v) => setState(() => _accountId = v),
              ),
              if (_type == TxType.transfer) ...[
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue:
                      accounts.any((a) => a.account.id == _toAccountId)
                      ? _toAccountId
                      : null,
                  decoration: const InputDecoration(labelText: 'To account'),
                  items: [
                    for (final a in accounts.where(
                      (a) => a.account.id != from.account.id,
                    ))
                      DropdownMenuItem(
                        value: a.account.id,
                        child: Text(a.account.name),
                      ),
                  ],
                  onChanged: (v) => setState(() => _toAccountId = v),
                ),
                if (cross) ...[
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _received,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Amount received (${to.currency.code})',
                      helperText:
                          'The exchange rate is recorded from the two amounts.',
                    ),
                  ),
                ],
              ] else ...[
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    Text('Category', style: t.titleMedium),
                    const Spacer(),
                    if (_type == TxType.expense)
                      TextButton.icon(
                        icon: const Icon(Icons.call_split),
                        label: Text(_split ? 'Single category' : 'Split'),
                        onPressed: () => setState(() {
                          _split = !_split;
                          if (_split && _splits.isEmpty) {
                            _splits.addAll([_SplitRow(null), _SplitRow(null)]);
                          }
                        }),
                      ),
                  ],
                ),
                if (!_split)
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      for (final c in kindCats)
                        ChoiceChip(
                          avatar: Icon(
                            categoryIconFor(c.iconKey),
                            size: 18,
                            color: Color(c.colorValue),
                          ),
                          label: Text(tree.label(c.id)),
                          selected: _categoryId == c.id,
                          onSelected: (_) {
                            HapticFeedback.selectionClick();
                            setState(() => _categoryId = c.id);
                          },
                        ),
                    ],
                  )
                else
                  _SplitEditor(
                    rows: _splits,
                    categories: kindCats,
                    labelOf: tree.label,
                    currency: cur,
                    total: _amount.text,
                    onChanged: () => setState(() {}),
                  ),
                const SizedBox(height: AppSpacing.lg),
                _MerchantField(
                  controller: _merchant,
                  focusNode: _merchantFocus,
                  suggestions:
                      ref.watch(merchantSuggestionsProvider).value ?? const [],
                  onPicked: _applyMerchantDefault,
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _description,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(AppDates.weekdayDate().add_jm().format(_date)),
                onTap: _pickDate,
              ),
              if (receiptsSupported && _type != TxType.transfer)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Row(
                    children: [
                      if (_receipt != null) ...[
                        ReceiptThumb(fileName: _receipt!),
                        const SizedBox(width: AppSpacing.md),
                      ],
                      OutlinedButton.icon(
                        icon: const Icon(Icons.receipt_long_outlined),
                        label: Text(
                          _receipt == null ? 'Attach receipt' : 'Replace',
                        ),
                        onPressed: _attachReceipt,
                      ),
                      if (_receipt != null)
                        IconButton(
                          tooltip: 'Remove receipt',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: _removeReceipt,
                        ),
                    ],
                  ),
                ),
              TextButton.icon(
                icon: Icon(_showMore ? Icons.expand_less : Icons.expand_more),
                label: const Text('Notes & tags'),
                onPressed: () => setState(() => _showMore = !_showMore),
              ),
              if (_showMore) ...[
                TextField(
                  controller: _notes,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Notes'),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _tagInput,
                  onSubmitted: (_) => _addTag(),
                  decoration: InputDecoration(
                    labelText: 'Add tag',
                    suffixIcon: IconButton(
                      tooltip: 'Add tag',
                      icon: const Icon(Icons.add),
                      onPressed: _addTag,
                    ),
                  ),
                ),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    for (final tag in _tags)
                      InputChip(
                        label: Text(tag),
                        onDeleted: () => setState(() => _tags.remove(tag)),
                      ),
                  ],
                ),
                Builder(
                  builder: (context) {
                    final chosen = _tags.map((e) => e.toLowerCase()).toSet();
                    final free = [
                      for (final g
                          in ref.watch(tagsProvider).value ?? const <Tag>[])
                        if (!g.isArchived &&
                            !chosen.contains(g.name.toLowerCase()))
                          g,
                    ];
                    if (free.isEmpty) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: Wrap(
                        spacing: AppSpacing.sm,
                        children: [
                          for (final g in free.take(12))
                            ActionChip(
                              avatar: Icon(
                                Icons.sell,
                                size: 16,
                                color: Color(tagColorOf(g)),
                              ),
                              label: Text(g.name),
                              onPressed: () =>
                                  setState(() => _tags.add(g.name)),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton(
                onPressed: _saving ? null : () => _save(accounts),
                child: Text(_editing ? 'Save changes' : 'Save'),
              ),
              if (_type != TxType.transfer)
                TextButton.icon(
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('Save as quick entry'),
                  onPressed: () => _saveTemplate(accounts),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SplitEditor extends StatelessWidget {
  const _SplitEditor({
    required this.rows,
    required this.categories,
    required this.labelOf,
    required this.currency,
    required this.total,
    required this.onChanged,
  });
  final List<_SplitRow> rows;
  final List<Category> categories;
  final String Function(String id) labelOf;
  final Currency currency;
  final String total;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    int? sum() {
      try {
        return rows.fold<int>(
          0,
          (a, r) =>
              a +
              (r.amountCtl.text.isEmpty
                  ? 0
                  : Money.parse(r.amountCtl.text, currency).minorUnits),
        );
      } on FormatException {
        return null;
      }
    }

    int? totalMinor;
    try {
      totalMinor = Money.parse(total, currency).minorUnits;
    } on FormatException {
      totalMinor = null;
    }
    final s = sum();
    final remaining = (s != null && totalMinor != null) ? totalMinor - s : null;
    return Column(
      children: [
        for (var i = 0; i < rows.length; i++)
          Row(
            children: [
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: rows[i].categoryId,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: [
                    for (final c in categories)
                      DropdownMenuItem(value: c.id, child: Text(labelOf(c.id))),
                  ],
                  onChanged: (v) {
                    rows[i].categoryId = v;
                    onChanged();
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: rows[i].amountCtl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Amount'),
                  onChanged: (_) => onChanged(),
                ),
              ),
              if (rows.length > 2)
                IconButton(
                  tooltip: 'Remove split',
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () {
                    rows.removeAt(i).amountCtl.dispose();
                    onChanged();
                  },
                ),
            ],
          ),
        Row(
          children: [
            TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Add part'),
              onPressed: () {
                rows.add(_SplitRow(null));
                onChanged();
              },
            ),
            const Spacer(),
            if (remaining != null)
              Text(
                remaining == 0
                    ? 'Fully allocated'
                    : 'Remaining ${Money(remaining, currency).format()}',
                style: TextStyle(
                  color: remaining == 0 ? AppColors.income : AppColors.warning,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _MerchantField extends StatelessWidget {
  const _MerchantField({
    required this.controller,
    required this.focusNode,
    required this.suggestions,
    required this.onPicked,
  });
  final TextEditingController controller;
  final FocusNode focusNode;
  final List<String> suggestions;

  /// Called with the merchant name when one is chosen from the directory.
  final void Function(String name) onPicked;

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<String>(
      textEditingController: controller,
      focusNode: focusNode,
      optionsBuilder: (v) {
        final q = v.text.trim().toLowerCase();
        if (q.isEmpty) return const Iterable<String>.empty();
        return suggestions.where(
          (s) => s.toLowerCase().contains(q) && s.toLowerCase() != q,
        );
      },
      fieldViewBuilder: (context, ctl, focus, _) => TextField(
        controller: ctl,
        focusNode: focus,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          labelText: 'Merchant / payee (optional)',
        ),
      ),
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 4,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200, maxWidth: 360),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final o in options)
                  ListTile(
                    title: Text(o),
                    onTap: () {
                      onSelected(o);
                      onPicked(o);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Row of saved quick entries for the current type. Tapping fills the form.
class _QuickEntries extends ConsumerWidget {
  const _QuickEntries({required this.type, required this.onPick});
  final String type;
  final void Function(TransactionTemplate) onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all =
        ref.watch(templatesProvider).value ?? const <TransactionTemplate>[];
    final list = all.where((t) => t.type == type).toList();
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        children: [
          for (final t in list)
            InputChip(
              avatar: const Icon(Icons.bolt, size: 18),
              label: Text(t.name),
              onPressed: () => onPick(t),
              deleteButtonTooltipMessage: 'Delete quick entry ${t.name}',
              onDeleted: () =>
                  ref.read(templateRepositoryProvider).delete(t.id),
            ),
        ],
      ),
    );
  }
}
