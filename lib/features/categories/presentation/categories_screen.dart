import 'package:flutter/material.dart';

import '../../../design_system/components/error_state.dart';
import '../../../design_system/glass/glass_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../core/utils/dialogs.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../design_system/components/category_icon.dart';
import '../../../core/database/database_provider.dart';
import '../data/category_repository.dart';
import '../domain/category_tree.dart';
import '../../../design_system/components/brand_loader.dart';

const _palette = [
  0xFFF97316,
  0xFF22C55E,
  0xFF3B82F6,
  0xFFEC4899,
  0xFFEAB308,
  0xFF8B5CF6,
  0xFFEF4444,
  0xFF06B6D4,
  0xFF6366F1,
  0xFF14B8A6,
  0xFF94A3B8,
  0xFF10B981,
];

/// Transactions (incl. split parts) per category id, kept live.
final categoryUsageProvider = StreamProvider.autoDispose<Map<String, int>>((
  ref,
) {
  final db = ref.watch(appDatabaseProvider);
  return db
      .customSelect(
        'SELECT category_id AS id, COUNT(*) AS n FROM ('
        'SELECT category_id FROM transactions WHERE category_id IS NOT NULL '
        'UNION ALL SELECT category_id FROM transaction_splits) GROUP BY category_id',
        readsFrom: {db.transactions, db.transactionSplits},
      )
      .watch()
      .map(
        (rows) => {
          for (final r in rows) r.read<String>('id'): r.read<int>('n'),
        },
      );
});

class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  final _search = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(allCategoriesProvider);
    final usage = ref.watch(categoryUsageProvider).value ?? const {};
    return DefaultTabController(
      length: 2,
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: const Text('Categories'),
            bottom: const TabBar(
              tabs: [
                Tab(text: 'Expense'),
                Tab(text: 'Income'),
              ],
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            icon: const Icon(Icons.add),
            label: const Text('Add category'),
            onPressed: () => _edit(
              context,
              kind: DefaultTabController.of(context).index == 0
                  ? 'expense'
                  : 'income',
            ),
          ),
          body: all.when(
            loading: () => const Center(child: BrandLoader()),
            error: (_, _) => ErrorState(
              what: 'categories',
              onRetry: () => ref.invalidate(allCategoriesProvider),
            ),
            data: (list) {
              final tree = CategoryTree(list);
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      0,
                    ),
                    child: TextField(
                      controller: _search,
                      onChanged: (v) => setState(() => _q = v.trim()),
                      decoration: InputDecoration(
                        hintText: 'Search categories',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _q.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                icon: const Icon(Icons.close),
                                onPressed: () => setState(() {
                                  _search.clear();
                                  _q = '';
                                }),
                              ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        for (final kind in const ['expense', 'income'])
                          _list(context, tree, kind, usage),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _list(
    BuildContext context,
    CategoryTree tree,
    String kind,
    Map<String, int> usage,
  ) {
    final needle = _q.toLowerCase();
    final rows = tree.ordered(kind: kind, includeArchived: true).where((c) {
      if (needle.isEmpty) return true;
      // A parent stays visible when any of its subcategories match.
      bool hit(Category x) => x.name.toLowerCase().contains(needle);
      return hit(c) || tree.childrenOf(c.id).any(hit);
    }).toList();
    if (rows.isEmpty) {
      return Center(
        child: Text(
          _q.isEmpty ? 'No categories yet.' : 'No categories match “$_q”.',
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 100),
      children: [
        for (final c in rows)
          Padding(
            padding: EdgeInsets.only(left: c.parentId == null ? 0 : 28),
            child: ListTile(
              leading: CategoryIcon(
                iconKey: c.iconKey,
                color: Color(c.colorValue),
              ),
              title: Text(c.name),
              subtitle: Text(
                [
                  if (c.isArchived) 'Archived',
                  if (c.parentId == null && tree.hasChildren(c.id))
                    '${tree.childrenOf(c.id).length} subcategories',
                  '${usage[c.id] ?? 0} transactions',
                ].join(' · '),
              ),
              onTap: () => _edit(context, existing: c, kind: kind),
              trailing: PopupMenuButton<String>(
                tooltip: 'More actions for ${c.name}',
                onSelected: (v) => _action(context, c, v),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  if (c.parentId == null && !c.isArchived)
                    const PopupMenuItem(
                      value: 'sub',
                      child: Text('Add subcategory'),
                    ),
                  PopupMenuItem(
                    value: 'archive',
                    child: Text(c.isArchived ? 'Restore' : 'Archive'),
                  ),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _action(BuildContext context, Category c, String v) async {
    final repo = ref.read(categoryRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      switch (v) {
        case 'edit':
          await _edit(context, existing: c, kind: c.kind);
        case 'sub':
          await _edit(context, kind: c.kind, parentId: c.id);
        case 'archive':
          await repo.setArchived(c.id, !c.isArchived);
        case 'delete':
          final ok = await _confirmDelete(context, c);
          if (ok != true) return;
          await repo.delete(c.id);
          messenger.showSnackBar(SnackBar(content: Text('Deleted ${c.name}.')));
      }
    } on FinanceException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<bool?> _confirmDelete(BuildContext context, Category c) =>
      showDialog<bool>(
        context: context,
        builder: (d) => GlassAlertDialog(
          title: Text('Delete ${c.name}?'),
          content: const Text(
            'Only categories that nothing uses can be deleted. '
            'Otherwise archive it to keep your history intact.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );

  Future<void> _edit(
    BuildContext context, {
    Category? existing,
    required String kind,
    String? parentId,
  }) async {
    final name = TextEditingController(text: existing?.name ?? '');
    var color = existing?.colorValue ?? _palette.first;
    var icon = existing?.iconKey ?? 'other';
    String? parent = existing?.parentId ?? parentId;
    String? error;
    final repo = ref.read(categoryRepositoryProvider);
    final tree = ref.read(categoryTreeProvider);
    // Only top-level categories of the same type can be parents, and a
    // category that already has subcategories cannot become one.
    final canHaveParent = existing == null || !tree.hasChildren(existing.id);
    final parents = [
      for (final c in tree.ordered(kind: kind))
        if (c.parentId == null && c.id != existing?.id) c,
    ];
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => GlassAlertDialog(
          title: Text(
            existing == null
                ? (parent == null ? 'New $kind category' : 'New subcategory')
                : 'Edit category',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: name,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Name',
                    errorText: error,
                  ),
                ),
                if (canHaveParent) ...[
                  const SizedBox(height: AppSpacing.md),
                  DropdownButtonFormField<String?>(
                    initialValue: parent,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Parent'),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('None (top-level)'),
                      ),
                      for (final p in parents)
                        DropdownMenuItem<String?>(
                          value: p.id,
                          child: Text(p.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => parent = v),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final v in _palette)
                      GestureDetector(
                        onTap: () => setState(() => color = v),
                        child: CircleAvatar(
                          radius: 14,
                          backgroundColor: Color(v),
                          child: color == v
                              ? const Icon(
                                  Icons.check,
                                  size: 16,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in categoryIcons.entries)
                      ChoiceChip(
                        label: Icon(e.value, size: 18),
                        selected: icon == e.key,
                        onSelected: (_) => setState(() => icon = e.key),
                      ),
                  ],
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
                  if (existing == null) {
                    await repo.add(
                      name: name.text,
                      kind: kind,
                      color: color,
                      iconKey: icon,
                      parentId: parent,
                    );
                  } else {
                    await repo.update(
                      existing.id,
                      name: name.text,
                      color: color,
                      iconKey: icon,
                      parentId: parent,
                      changeParent: canHaveParent,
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
}
