import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design_system/components/error_state.dart';
import '../../../core/utils/app_dates.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../design_system/components/brand_loader.dart';
import '../../../design_system/glass/glass_card.dart';
import '../../../design_system/glass/glass_dialog.dart';
import '../../transactions/domain/transaction_input.dart';
import '../../transactions/presentation/transaction_list_view.dart';
import '../data/tag_repository.dart';
import 'tags_screen.dart';

class TagDetailScreen extends ConsumerWidget {
  const TagDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(tagProvider(id))
        .when(
          loading: () => Scaffold(
            appBar: AppBar(),
            body: const Center(child: BrandLoader()),
          ),
          error: (_, _) => Scaffold(
            appBar: AppBar(),
            body: ErrorState(
              what: 'this tag',
              onRetry: () => ref.invalidate(tagProvider(id)),
            ),
          ),
          data: (s) => s == null
              ? Scaffold(
                  appBar: AppBar(),
                  body: const Center(child: Text('This tag no longer exists.')),
                )
              : _Body(summary: s),
        );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.summary});
  final TagSummary summary;

  void _say(BuildContext context, String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _merge(BuildContext context, WidgetRef ref) async {
    final others =
        (await ref
                .read(tagRepositoryProvider)
                .watchDirectory(includeArchived: true)
                .first)
            .where((s) => s.tag.id != summary.tag.id)
            .toList();
    if (!context.mounted) return;
    if (others.isEmpty) {
      _say(context, 'There is no other tag to merge into.');
      return;
    }
    final target = await showDialog<TagSummary>(
      context: context,
      builder: (c) => GlassAlertDialog(
        title: Text('Merge “${summary.tag.name}” into…'),
        content: SizedBox(
          width: 360,
          height: 320,
          child: ListView(
            children: [
              for (final o in others)
                ListTile(
                  leading: Icon(Icons.sell, color: Color(tagColorOf(o.tag))),
                  title: Text(o.tag.name),
                  subtitle: Text('${o.transactionCount} transactions'),
                  onTap: () => Navigator.pop(c, o),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (target == null || !context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => GlassAlertDialog(
        title: const Text('Merge tags?'),
        content: Text(
          'All ${summary.transactionCount} transactions tagged “${summary.tag.name}” '
          'will be tagged “${target.tag.name}” instead, and “${summary.tag.name}” '
          'will be removed. No transaction is changed otherwise.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Merge'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await ref
          .read(tagRepositoryProvider)
          .merge(summary.tag.id, target.tag.id);
      if (context.mounted) {
        context.pushReplacement('/tags/${target.tag.id}');
      }
    } on FinanceException catch (e) {
      if (context.mounted) _say(context, e.message);
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final n = summary.transactionCount;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => GlassAlertDialog(
        title: const Text('Delete tag?'),
        content: Text(
          n == 0
              ? '“${summary.tag.name}” will be deleted.'
              : '“${summary.tag.name}” will be removed from its $n transactions. '
                    'The transactions themselves are not changed. Archive the '
                    'tag instead to keep it on them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await ref.read(tagRepositoryProvider).delete(summary.tag.id);
      if (context.mounted) context.pop();
    } on FinanceException catch (e) {
      if (context.mounted) _say(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tag = summary.tag;
    final t = Theme.of(context).textTheme;
    final color = Color(tagColorOf(tag));
    return Scaffold(
      appBar: AppBar(
        title: Text(tag.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showTagEditor(context, ref, existing: tag),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'merge':
                  _merge(context, ref);
                case 'archive':
                  ref
                      .read(tagRepositoryProvider)
                      .setArchived(tag.id, !tag.isArchived);
                case 'delete':
                  _delete(context, ref);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'merge', child: Text('Merge into…')),
              PopupMenuItem(
                value: 'archive',
                child: Text(tag.isArchived ? 'Restore' : 'Archive'),
              ),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          GlassCard(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: color.withValues(alpha: 0.2),
                    child: Icon(Icons.sell, color: color),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (tag.isArchived)
                          Text('Archived', style: t.labelLarge),
                        Text(
                          '${summary.transactionCount} transactions',
                          style: t.titleMedium,
                        ),
                        Text(
                          summary.lastAt == null
                              ? 'Not used yet'
                              : 'Last used ${AppDates.date().format(summary.lastAt!)}',
                          style: t.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Transactions', style: t.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            height: 460,
            child: TransactionListView(
              key: ValueKey('tag-${tag.id}'),
              filter: TransactionFilter(tagIds: {tag.id}),
            ),
          ),
        ],
      ),
    );
  }
}
