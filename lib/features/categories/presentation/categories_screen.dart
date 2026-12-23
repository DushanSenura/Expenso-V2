import 'package:flutter/material.dart';

import '../../../design_system/components/error_state.dart';
import '../../../design_system/glass/glass_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../core/utils/dialogs.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../design_system/components/category_icon.dart';
import '../data/category_repository.dart';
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

class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(allCategoriesProvider);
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
              ref,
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
            data: (list) => TabBarView(
              children: [
                for (final kind in const ['expense', 'income'])
                  ListView(
                    padding: const EdgeInsets.only(bottom: 100),
                    children: [
                      for (final c in list.where((c) => c.kind == kind))
                        ListTile(
                          leading: CategoryIcon(
                            iconKey: c.iconKey,
                            color: Color(c.colorValue),
                          ),
                          title: Text(c.name),
                          subtitle: c.isArchived
                              ? const Text('Archived')
                              : null,
                          onTap: () =>
                              _edit(context, ref, existing: c, kind: kind),
                          trailing: IconButton(
                            tooltip: c.isArchived ? 'Restore' : 'Archive',
                            icon: Icon(
                              c.isArchived
                                  ? Icons.unarchive_outlined
                                  : Icons.archive_outlined,
                            ),
                            onPressed: () => ref
                                .read(categoryRepositoryProvider)
                                .setArchived(c.id, !c.isArchived),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref, {
    Category? existing,
    required String kind,
  }) async {
    final name = TextEditingController(text: existing?.name ?? '');
    var color = existing?.colorValue ?? _palette.first;
    var icon = existing?.iconKey ?? 'other';
    String? error;
    final repo = ref.read(categoryRepositoryProvider);
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => GlassAlertDialog(
          title: Text(
            existing == null ? 'New $kind category' : 'Edit category',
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
                    );
                  } else {
                    await repo.update(
                      existing.id,
                      name: name.text,
                      color: color,
                      iconKey: icon,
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
