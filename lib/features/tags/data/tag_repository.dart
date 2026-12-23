import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/utils/ids.dart';

/// Colours offered when creating or editing a tag.
const tagPalette = [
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

/// The tag's own colour, or a stable one derived from its name so old tags
/// look consistent without a migration rewriting them.
int tagColorOf(Tag t) {
  if (t.colorValue != null) return t.colorValue!;
  // A simple stable hash (String.hashCode is not guaranteed stable across runs).
  var h = 0;
  for (final u in t.name.toLowerCase().codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return tagPalette[h % tagPalette.length];
}

class TagSummary {
  const TagSummary({
    required this.tag,
    required this.transactionCount,
    required this.lastAt,
  });
  final Tag tag;
  final int transactionCount;
  final DateTime? lastAt;
}

String? cleanTagName(String? raw) {
  final t = raw?.trim().replaceAll(RegExp(r'\s+'), ' ');
  return t == null || t.isEmpty ? null : t;
}

class TagRepository {
  TagRepository(this._db);
  final AppDatabase _db;

  /// Live tag list with usage. Archived tags only when [includeArchived].
  Stream<List<TagSummary>> watchDirectory({
    bool includeArchived = false,
    String query = '',
  }) {
    final q = query.trim().toLowerCase();
    return _db
        .customSelect(
          'SELECT g.id AS id, COUNT(tt.transaction_id) AS n, '
          'MAX(t.occurred_at) AS last FROM tags g '
          'LEFT JOIN transaction_tags tt ON tt.tag_id = g.id '
          'LEFT JOIN transactions t ON t.id = tt.transaction_id '
          'GROUP BY g.id',
          readsFrom: {_db.tags, _db.transactionTags, _db.transactions},
        )
        .watch()
        .asyncMap((rows) async {
          final stats = {
            for (final r in rows)
              r.read<String>('id'): (
                r.read<int>('n'),
                r.read<DateTime?>('last'),
              ),
          };
          final tags = await _db.select(_db.tags).get();
          return [
            for (final t in tags)
              if ((includeArchived || !t.isArchived) &&
                  (q.isEmpty || t.name.toLowerCase().contains(q)))
                TagSummary(
                  tag: t,
                  transactionCount: stats[t.id]?.$1 ?? 0,
                  lastAt: stats[t.id]?.$2,
                ),
          ]..sort(
            (a, b) =>
                a.tag.name.toLowerCase().compareTo(b.tag.name.toLowerCase()),
          );
        });
  }

  Stream<TagSummary?> watchOne(String id) => watchDirectory(
    includeArchived: true,
  ).map((l) => l.where((s) => s.tag.id == id).firstOrNull);

  Future<String> create(String name, {int? color}) async {
    final n = cleanTagName(name);
    if (n == null) throw const FinanceException('Enter a tag name.');
    final id = newId();
    await _db.transaction(() async {
      await _assertNameFree(n, exceptId: null);
      await _db
          .into(_db.tags)
          .insert(
            TagsCompanion.insert(id: id, name: n, colorValue: Value(color)),
          );
      await _db.audit('tag', id, 'create');
    });
    return id;
  }

  Future<void> update(String id, {required String name, int? color}) async {
    final n = cleanTagName(name);
    if (n == null) throw const FinanceException('Enter a tag name.');
    await _db.transaction(() async {
      final current = await (_db.select(
        _db.tags,
      )..where((t) => t.id.equals(id))).getSingle();
      await _assertNameFree(n, exceptId: id);
      await (_db.update(_db.tags)..where((t) => t.id.equals(id))).write(
        TagsCompanion(name: Value(n), colorValue: Value(color)),
      );
      await _db.audit('tag', id, n != current.name ? 'rename' : 'update');
    });
  }

  Future<void> setArchived(String id, bool archived) =>
      _db.transaction(() async {
        await (_db.update(_db.tags)..where((t) => t.id.equals(id))).write(
          TagsCompanion(isArchived: Value(archived)),
        );
        await _db.audit('tag', id, archived ? 'archive' : 'unarchive');
      });

  /// Moves every transaction of [sourceId] onto [targetId] (a transaction that
  /// already carries both keeps a single link) and removes the source tag.
  /// All or nothing; no transaction is created, changed or deleted.
  Future<int> merge(String sourceId, String targetId) async {
    if (sourceId == targetId) {
      throw const FinanceException('Choose a different tag to merge into.');
    }
    late int moved;
    await _db.transaction(() async {
      await (_db.select(
        _db.tags,
      )..where((t) => t.id.equals(sourceId))).getSingle();
      await (_db.select(
        _db.tags,
      )..where((t) => t.id.equals(targetId))).getSingle();
      final links = await (_db.select(
        _db.transactionTags,
      )..where((l) => l.tagId.equals(sourceId))).get();
      moved = links.length;
      for (final l in links) {
        await _db
            .into(_db.transactionTags)
            .insert(
              TransactionTagsCompanion.insert(
                transactionId: l.transactionId,
                tagId: targetId,
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
      await (_db.delete(
        _db.transactionTags,
      )..where((l) => l.tagId.equals(sourceId))).go();
      await (_db.delete(_db.tags)..where((t) => t.id.equals(sourceId))).go();
      await _db.audit('tag', targetId, 'merge', '$moved transactions');
      await _db.audit('tag', sourceId, 'delete', 'merged into another tag');
    });
    return moved;
  }

  /// Deletes the tag and detaches it from its transactions. The transactions
  /// themselves are untouched. Returns how many were detached.
  Future<int> delete(String id) async {
    late int detached;
    await _db.transaction(() async {
      await (_db.select(_db.tags)..where((t) => t.id.equals(id))).getSingle();
      final links = await (_db.select(
        _db.transactionTags,
      )..where((l) => l.tagId.equals(id))).get();
      detached = links.length;
      await (_db.delete(
        _db.transactionTags,
      )..where((l) => l.tagId.equals(id))).go();
      await (_db.delete(_db.tags)..where((t) => t.id.equals(id))).go();
      await _db.audit('tag', id, 'delete', '$detached transactions detached');
    });
    return detached;
  }

  Future<void> _assertNameFree(String name, {required String? exceptId}) async {
    final dup = await (_db.select(
      _db.tags,
    )..where((t) => t.name.lower().equals(name.toLowerCase()))).get();
    if (dup.any((t) => t.id != exceptId)) {
      throw const FinanceException('A tag with that name already exists.');
    }
  }
}

final tagRepositoryProvider = Provider(
  (ref) => TagRepository(ref.watch(appDatabaseProvider)),
);

final tagDirectoryProvider = StreamProvider.autoDispose
    .family<List<TagSummary>, ({String query, bool archived})>(
      (ref, a) => ref
          .watch(tagRepositoryProvider)
          .watchDirectory(includeArchived: a.archived, query: a.query),
    );

final tagProvider = StreamProvider.autoDispose.family<TagSummary?, String>(
  (ref, id) => ref.watch(tagRepositoryProvider).watchOne(id),
);
