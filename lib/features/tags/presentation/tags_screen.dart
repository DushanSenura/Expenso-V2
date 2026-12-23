import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design_system/components/error_state.dart';
import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/utils/dialogs.dart';
import '../../../design_system/components/brand_loader.dart';
import '../../../design_system/components/empty_state.dart';
import '../../../design_system/glass/glass_card.dart';
import '../../../design_system/glass/glass_dialog.dart';
import '../data/tag_repository.dart';

class TagsScreen extends ConsumerStatefulWidget {
  const TagsScreen({super.key});
  @override
  ConsumerState<TagsScreen> createState() => _TagsScreenState();
}

class _TagsScreenState extends ConsumerState<TagsScreen> {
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
      tagDirectoryProvider((query: _query, archived: _archived)),
    );
    final df = AppDates.date();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tags'),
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
        label: const Text('Add tag'),
        onPressed: () => showTagEditor(context, ref),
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
                hintText: 'Search tags',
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
                what: 'tags',
                onRetry: () => ref.invalidate(
                  tagDirectoryProvider((query: _query, archived: _archived)),
                ),
              ),
              data: (items) {
                if (items.isEmpty) {
                  return EmptyState(
                    icon: Icons.sell_outlined,
                    title: _query.isEmpty ? 'No tags yet' : 'No matches',
                    message: _query.isEmpty
                        ? 'Add tags to transactions, or create one here.'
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
                    final color = Color(tagColorOf(s.tag));
                    return GlassCard(
                      child: ListTile(
                        onTap: () => context.push('/tags/${s.tag.id}'),
                        leading: CircleAvatar(
                          backgroundColor: color.withValues(alpha: 0.2),
                          child: Icon(Icons.sell, color: color, size: 20),
                        ),
                        title: Text(
                          s.tag.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          [
                            if (s.tag.isArchived) 'Archived',
                            '${s.transactionCount} '
                                'transaction${s.transactionCount == 1 ? '' : 's'}',
                            if (s.lastAt != null)
                              'last ${df.format(s.lastAt!)}',
                          ].join(' · '),
                        ),
                        trailing: const Icon(Icons.chevron_right),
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

/// Add ([existing] null) or edit a tag: name and colour.
Future<void> showTagEditor(
  BuildContext context,
  WidgetRef ref, {
  Tag? existing,
}) async {
  final name = TextEditingController(text: existing?.name ?? '');
  var color = existing == null ? tagPalette.first : tagColorOf(existing);
  String? error;
  final repo = ref.read(tagRepositoryProvider);
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => GlassAlertDialog(
        title: Text(existing == null ? 'New tag' : 'Edit tag'),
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
                  for (final v in tagPalette)
                    Semantics(
                      button: true,
                      selected: color == v,
                      label: 'Colour option',
                      child: GestureDetector(
                        onTap: () => setState(() => color = v),
                        child: CircleAvatar(
                          radius: 16,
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
          FilledButton(
            onPressed: () async {
              try {
                if (existing == null) {
                  await repo.create(name.text, color: color);
                } else {
                  await repo.update(existing.id, name: name.text, color: color);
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
