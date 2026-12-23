import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design_system/components/error_state.dart';
import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../../core/utils/dialogs.dart';
import '../../../design_system/components/brand_loader.dart';
import '../../../design_system/components/empty_state.dart';
import '../../../design_system/glass/glass_card.dart';
import '../../../design_system/glass/glass_dialog.dart';
import '../../categories/data/category_repository.dart';
import '../../settings/application/privacy_controller.dart';
import '../data/merchant_repository.dart';

/// "LKR 1,200.00 · USD 5.00", or a dash when nothing was spent.
String spentLabel(Map<String, int> byCurrency, {required bool hidden}) {
  if (byCurrency.isEmpty) return '—';
  if (hidden) return '••••';
  return byCurrency.entries
      .map((e) => Money(e.value, Currency.byCode(e.key)).format())
      .join(' · ');
}

class MerchantsScreen extends ConsumerStatefulWidget {
  const MerchantsScreen({super.key});
  @override
  ConsumerState<MerchantsScreen> createState() => _MerchantsScreenState();
}

class _MerchantsScreenState extends ConsumerState<MerchantsScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  bool _archived = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(
      merchantDirectoryProvider((query: _query, archived: _archived)),
    );
    final hidden = ref.watch(hideBalancesProvider);
    final cats = {
      for (final c in ref.watch(allCategoriesProvider).value ?? <Category>[])
        c.id: c,
    };
    final df = AppDates.date();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Merchants'),
        actions: [
          IconButton(
            tooltip: _archived ? 'Hide archived' : 'Show archived',
            icon: Icon(
              _archived ? Icons.inventory_2 : Icons.inventory_2_outlined,
            ),
            onPressed: () => setState(() => _archived = !_archived),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Add merchant'),
        onPressed: () => showMerchantEditor(context, ref),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: TextField(
              controller: _search,
              onChanged: (q) {
                _debounce?.cancel();
                _debounce = Timer(
                  const Duration(milliseconds: 250),
                  () => setState(() => _query = q),
                );
              },
              decoration: InputDecoration(
                hintText: 'Search merchants',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                      ),
                border: const OutlineInputBorder(
                  borderRadius: BorderRadius.all(
                    Radius.circular(AppRadii.pill),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: list.when(
              loading: () => const Center(child: BrandLoader()),
              error: (_, _) => ErrorState(
                what: 'merchants',
                onRetry: () => ref.invalidate(
                  merchantDirectoryProvider((
                    query: _query,
                    archived: _archived,
                  )),
                ),
              ),
              data: (items) {
                if (items.isEmpty) {
                  return EmptyState(
                    icon: Icons.storefront_outlined,
                    title: _query.isEmpty ? 'No merchants yet' : 'No matches',
                    message: _query.isEmpty
                        ? 'Merchants are added as you record transactions, or add one yourself.'
                        : 'Try a different search.',
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    100,
                  ),
                  itemCount: items.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.sm),
                  itemBuilder: (context, i) {
                    final s = items[i];
                    final m = s.merchant;
                    final cat = cats[m.defaultCategoryId];
                    final t = Theme.of(context).textTheme;
                    return GlassCard(
                      child: ListTile(
                        onTap: () => context.push('/merchants/${m.id}'),
                        leading: CircleAvatar(
                          backgroundColor: cat == null
                              ? context.palette.surfaceHigh
                              : Color(cat.colorValue).withValues(alpha: 0.2),
                          child: Text(
                            m.name.characters.first.toUpperCase(),
                            style: t.titleMedium,
                          ),
                        ),
                        title: Text(
                          m.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          [
                            if (m.isArchived) 'Archived',
                            if (cat != null) cat.name,
                            '${s.transactionCount} '
                                'transaction${s.transactionCount == 1 ? '' : 's'}',
                            if (s.lastAt != null)
                              'last ${df.format(s.lastAt!)}',
                          ].join(' · '),
                        ),
                        // Bounded, so a large amount at big text scales down
                        // instead of consuming the whole tile.
                        trailing: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 110),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              spentLabel(s.spentByCurrency, hidden: hidden),
                              style: t.titleSmall,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Add ([existing] null) or edit a merchant. Returns after the dialog closes.
Future<void> showMerchantEditor(
  BuildContext context,
  WidgetRef ref, {
  Merchant? existing,
}) async {
  final name = TextEditingController(text: existing?.name ?? '');
  String? categoryId = existing?.defaultCategoryId;
  String? error;
  final repo = ref.read(merchantRepositoryProvider);
  final cats = ref
      .read(categoriesProvider)
      .where((c) => c.kind == 'expense')
      .toList();
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => GlassAlertDialog(
        title: Text(existing == null ? 'New merchant' : 'Edit merchant'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: 'Name',
                  errorText: error,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<String?>(
                initialValue: categoryId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Default category (optional)',
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('None'),
                  ),
                  for (final cat in cats)
                    DropdownMenuItem<String?>(
                      value: cat.id,
                      child: Text(ref.read(categoryTreeProvider).label(cat.id)),
                    ),
                ],
                onChanged: (v) => setState(() => categoryId = v),
              ),
              if (existing != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Renaming updates the name on all of this merchant’s transactions.',
                  style: Theme.of(c).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                if (existing == null) {
                  await repo.create(name.text, defaultCategoryId: categoryId);
                } else {
                  await repo.update(
                    existing.id,
                    name: name.text,
                    defaultCategoryId: categoryId,
                  );
                }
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
  disposeAfterDialog([name]);
}
