import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/database/app_database.dart';
import '../../../core/money/money.dart';
import '../../../design_system/glass/glass_card.dart';
import '../../accounts/data/account_repository.dart';
import '../../../design_system/glass/glass_dialog.dart';
import '../../categories/data/category_repository.dart';
import '../../merchants/data/merchant_repository.dart';
import '../../profile/data/primary_currency.dart';
import '../application/transaction_list_controller.dart';
import '../data/transaction_repository.dart';
import '../domain/transaction_input.dart';

Future<void> showTransactionFilterSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _FilterSheet(),
  );
}

class _FilterSheet extends ConsumerStatefulWidget {
  const _FilterSheet();
  @override
  ConsumerState<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<_FilterSheet> {
  late TransactionFilter _f = ref.read(transactionFilterProvider);
  late final _min = TextEditingController(
    text: _f.minMinor == null ? '' : _fmt(_f.minMinor!),
  );
  late final _max = TextEditingController(
    text: _f.maxMinor == null ? '' : _fmt(_f.maxMinor!),
  );
  String? _error;

  String _fmt(int minor) =>
      Money(minor, ref.read(primaryCurrencyProvider)).toDecimalString();

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  Set<String> _toggle(Set<String> s, String v) =>
      s.contains(v) ? ({...s}..remove(v)) : {...s, v};

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 5),
      initialDateRange: _f.from == null || _f.to == null
          ? null
          : DateTimeRange(start: _f.from!, end: _f.to!),
    );
    if (r == null) return;
    setState(
      () => _f = _f.copyWith(
        from: DateTime(r.start.year, r.start.month, r.start.day),
        to: DateTime(r.end.year, r.end.month, r.end.day, 23, 59, 59, 999),
      ),
    );
  }

  Future<void> _pickMerchant() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _MerchantPicker(),
    );
    if (name == null || !mounted) return;
    setState(() => _f = _f.copyWith(merchants: {..._f.merchants, name}));
  }

  void _apply() {
    final cur = ref.read(primaryCurrencyProvider);
    int? parse(String s) =>
        s.trim().isEmpty ? null : Money.parse(s, cur).minorUnits;
    try {
      final lo = parse(_min.text);
      final hi = parse(_max.text);
      if (lo != null && hi != null && lo > hi) {
        setState(() => _error = 'Minimum must not exceed maximum.');
        return;
      }
      var next = _f.copyWith(clearAmounts: true);
      next = TransactionFilter(
        query: next.query,
        types: next.types,
        accountIds: next.accountIds,
        categoryIds: next.categoryIds,
        tagIds: next.tagIds,
        tagMatchAll: next.tagMatchAll,
        merchants: next.merchants,
        from: next.from,
        to: next.to,
        minMinor: lo,
        maxMinor: hi,
      );
      ref.read(transactionFilterProvider.notifier).set(next);
      Navigator.pop(context);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final accounts = ref.watch(allAccountsProvider).value ?? const [];
    final tree = ref.watch(categoryTreeProvider);
    final cats = tree.ordered(includeArchived: true);
    final tags = [
      for (final g in ref.watch(tagsProvider).value ?? const <Tag>[])
        if (!g.isArchived || _f.tagIds.contains(g.id)) g,
    ];
    final df = AppDates.date();
    Widget chips<T>(
      Iterable<T> items,
      String Function(T) label,
      String Function(T) id,
      Set<String> selected,
      void Function(String) onTap,
    ) => Wrap(
      spacing: AppSpacing.sm,
      children: [
        for (final i in items)
          FilterChip(
            label: Text(label(i)),
            selected: selected.contains(id(i)),
            onSelected: (_) => onTap(id(i)),
          ),
      ],
    );

    return DraggableScrollableSheet(
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      expand: false,
      builder: (context, scroll) => GlassCard(
        radius: AppRadii.lg,
        child: ListView(
          controller: scroll,
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            Text('Filters', style: t.headlineMedium),
            const SizedBox(height: AppSpacing.md),
            Text('Type', style: t.titleMedium),
            chips<String>(
              const ['income', 'expense', 'transfer'],
              (s) => s[0].toUpperCase() + s.substring(1),
              (s) => s,
              _f.types,
              (v) =>
                  setState(() => _f = _f.copyWith(types: _toggle(_f.types, v))),
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Accounts', style: t.titleMedium),
            chips(
              accounts,
              (a) => a.account.name,
              (a) => a.account.id,
              _f.accountIds,
              (v) => setState(
                () => _f = _f.copyWith(accountIds: _toggle(_f.accountIds, v)),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Categories', style: t.titleMedium),
            chips(
              cats,
              (c) => tree.label(c.id),
              (c) => c.id,
              _f.categoryIds,
              (v) => setState(
                () => _f = _f.copyWith(categoryIds: _toggle(_f.categoryIds, v)),
              ),
            ),
            if (tags.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text('Tags', style: t.titleMedium),
              chips(
                tags,
                (c) => c.name,
                (c) => c.id,
                _f.tagIds,
                (v) => setState(
                  () => _f = _f.copyWith(tagIds: _toggle(_f.tagIds, v)),
                ),
              ),
              if (_f.tagIds.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Any tag')),
                      ButtonSegment(value: true, label: Text('All tags')),
                    ],
                    selected: {_f.tagMatchAll},
                    onSelectionChanged: (v) =>
                        setState(() => _f = _f.copyWith(tagMatchAll: v.first)),
                  ),
                ),
            ],
            const SizedBox(height: AppSpacing.md),
            Text('Merchants', style: t.titleMedium),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                for (final m in _f.merchants)
                  InputChip(
                    label: Text(m),
                    onDeleted: () => setState(
                      () => _f = _f.copyWith(
                        merchants: {..._f.merchants}..remove(m),
                      ),
                    ),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.add, size: 18),
                  label: const Text('Add merchant'),
                  onPressed: _pickMerchant,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Date range', style: t.titleMedium),
            Row(
              children: [
                Flexible(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.date_range),
                    onPressed: _pickRange,
                    label: Text(
                      _f.from == null
                          ? 'Any date'
                          : '${df.format(_f.from!)} – ${df.format(_f.to!)}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (_f.from != null)
                  IconButton(
                    tooltip: 'Clear dates',
                    icon: const Icon(Icons.close),
                    onPressed: () =>
                        setState(() => _f = _f.copyWith(clearDates: true)),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Amount (${ref.watch(primaryCurrencyProvider).code})',
              style: t.titleMedium,
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _min,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Min'),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: TextField(
                    controller: _max,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Max'),
                  ),
                ),
              ],
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                OutlinedButton(
                  onPressed: () {
                    ref.read(transactionFilterProvider.notifier).clear();
                    Navigator.pop(context);
                  },
                  child: const Text('Clear all'),
                ),
                const Spacer(),
                FilledButton(onPressed: _apply, child: const Text('Apply')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Searchable list of directory merchants; pops with the chosen name.
class _MerchantPicker extends ConsumerStatefulWidget {
  const _MerchantPicker();
  @override
  ConsumerState<_MerchantPicker> createState() => _MerchantPickerState();
}

class _MerchantPickerState extends ConsumerState<_MerchantPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final items =
        ref
            .watch(merchantDirectoryProvider((query: _q, archived: true)))
            .value ??
        const [];
    return GlassAlertDialog(
      title: const Text('Choose merchant'),
      content: SizedBox(
        width: 360,
        height: 360,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _q = v),
              decoration: const InputDecoration(
                hintText: 'Search',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? const Center(child: Text('No merchants found'))
                  : ListView(
                      children: [
                        for (final s in items)
                          ListTile(
                            title: Text(s.merchant.name),
                            subtitle: Text(
                              '${s.transactionCount} transactions',
                            ),
                            onTap: () =>
                                Navigator.pop(context, s.merchant.name),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
