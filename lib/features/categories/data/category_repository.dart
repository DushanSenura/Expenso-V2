import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/utils/ids.dart';
import '../domain/category_tree.dart';

class CategoryRepository {
  CategoryRepository(this._db);
  final AppDatabase _db;

  Stream<List<Category>> watchAll({bool includeArchived = false}) {
    final q = _db.select(_db.categories)
      ..orderBy([(c) => OrderingTerm.asc(c.name)]);
    if (!includeArchived) q.where((c) => c.isArchived.equals(false));
    return q.watch();
  }

  Future<String> add({
    required String name,
    required String kind,
    required int color,
    required String iconKey,
    String? parentId,
  }) async {
    final n = name.trim();
    if (n.isEmpty) throw const FinanceException('Enter a category name.');
    final id = newId();
    await _db.transaction(() async {
      if (parentId != null) await _requireValidParent(parentId, kind: kind);
      await _requireUniqueName(n, kind: kind, parentId: parentId);
      await _db
          .into(_db.categories)
          .insert(
            CategoriesCompanion.insert(
              id: id,
              name: n,
              kind: kind,
              colorValue: color,
              iconKey: iconKey,
              createdAt: DateTime.now(),
              parentId: Value(parentId),
            ),
          );
      await _db.audit('category', id, 'create');
    });
    return id;
  }

  Future<void> update(
    String id, {
    required String name,
    required int color,
    required String iconKey,
    String? parentId,
    bool changeParent = false,
  }) async {
    final n = name.trim();
    if (n.isEmpty) throw const FinanceException('Enter a category name.');
    await _db.transaction(() async {
      final current = await (_db.select(
        _db.categories,
      )..where((c) => c.id.equals(id))).getSingle();
      final newParent = changeParent ? parentId : current.parentId;
      if (changeParent && newParent != null) {
        if (newParent == id) {
          throw const FinanceException('A category cannot be its own parent.');
        }
        final hasKids =
            await (_db.select(_db.categories)
                  ..where((c) => c.parentId.equals(id))
                  ..limit(1))
                .get();
        if (hasKids.isNotEmpty) {
          throw const FinanceException(
            'This category has subcategories, so it cannot become one.',
          );
        }
        await _requireValidParent(newParent, kind: current.kind);
      }
      await _requireUniqueName(
        n,
        kind: current.kind,
        parentId: newParent,
        exceptId: id,
      );
      await (_db.update(_db.categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(
          name: Value(n),
          colorValue: Value(color),
          iconKey: Value(iconKey),
          parentId: changeParent ? Value(newParent) : const Value.absent(),
        ),
      );
      await _db.audit('category', id, 'update');
    });
  }

  /// A parent must exist, be top-level (two levels at most) and share the
  /// kind (income/expense) of the subcategory.
  Future<void> _requireValidParent(
    String parentId, {
    required String kind,
  }) async {
    final p = await (_db.select(
      _db.categories,
    )..where((c) => c.id.equals(parentId))).getSingleOrNull();
    if (p == null) {
      throw const FinanceException('That parent no longer exists.');
    }
    if (p.parentId != null) {
      throw const FinanceException(
        'Subcategories can only be one level deep. Pick a top-level parent.',
      );
    }
    if (p.kind != kind) {
      throw const FinanceException(
        'A subcategory must be the same type (income or expense) as its parent.',
      );
    }
  }

  /// Names are unique per type among top-level categories, and unique within
  /// the same parent for subcategories (case-insensitive).
  Future<void> _requireUniqueName(
    String name, {
    required String kind,
    required String? parentId,
    String? exceptId,
  }) async {
    final q = _db.select(_db.categories)
      ..where(
        (c) =>
            c.name.lower().equals(name.toLowerCase()) &
            c.kind.equals(kind) &
            (parentId == null
                ? c.parentId.isNull()
                : c.parentId.equals(parentId)),
      );
    if (exceptId != null) q.where((c) => c.id.equals(exceptId).not());
    if ((await q.get()).isNotEmpty) {
      throw const FinanceException('That category already exists.');
    }
  }

  /// Archive instead of delete so historical transactions keep their category.
  /// Archiving a parent archives its subcategories with it.
  Future<void> setArchived(String id, bool archived) => _db.transaction(
    () async {
      if (!archived) {
        // A subcategory cannot be active under an archived parent.
        final c = await (_db.select(
          _db.categories,
        )..where((c) => c.id.equals(id))).getSingleOrNull();
        final pid = c?.parentId;
        if (pid != null) {
          final p = await (_db.select(
            _db.categories,
          )..where((x) => x.id.equals(pid))).getSingleOrNull();
          if (p != null && p.isArchived) {
            throw const FinanceException('Restore the parent category first.');
          }
        }
      }
      final ids = [
        id,
        if (archived)
          ...(await (_db.select(
            _db.categories,
          )..where((c) => c.parentId.equals(id))).get()).map((c) => c.id),
      ];
      for (final cid in ids) {
        await (_db.update(_db.categories)..where((c) => c.id.equals(cid)))
            .write(CategoriesCompanion(isArchived: Value(archived)));
        await _db.audit('category', cid, archived ? 'archive' : 'unarchive');
      }
    },
  );

  /// How many records refer to this category (transactions, split parts,
  /// budgets, templates, recurring rules, bills, subscriptions, automation
  /// rules, merchant defaults) plus its subcategories.
  Future<int> usageCount(String id) async {
    const sources = [
      'SELECT COUNT(*) AS c FROM transactions WHERE category_id = ?1',
      'SELECT COUNT(*) AS c FROM transaction_splits WHERE category_id = ?1',
      'SELECT COUNT(*) AS c FROM budget_plans WHERE category_id = ?1',
      'SELECT COUNT(*) AS c FROM transaction_templates WHERE category_id = ?1',
      'SELECT COUNT(*) AS c FROM recurring_rules WHERE category_id = ?1',
      'SELECT COUNT(*) AS c FROM bills WHERE category_id = ?1',
      'SELECT COUNT(*) AS c FROM subscriptions WHERE category_id = ?1',
      'SELECT COUNT(*) AS c FROM merchants WHERE default_category_id = ?1',
      'SELECT COUNT(*) AS c FROM savings_rules WHERE income_category_id = ?1',
      'SELECT COUNT(*) AS c FROM categories WHERE parent_id = ?1',
    ];
    var total = 0;
    for (final sql in sources) {
      final r = await _db
          .customSelect(sql, variables: [Variable.withString(id)])
          .getSingle();
      total += r.read<int>('c');
    }
    return total;
  }

  /// Transactions (including split parts) filed under this category alone.
  Future<int> transactionCount(String id) async {
    final r = await _db
        .customSelect(
          'SELECT (SELECT COUNT(*) FROM transactions WHERE category_id = ?1) + '
          '(SELECT COUNT(*) FROM transaction_splits WHERE category_id = ?1) AS c',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    return r.read<int>('c');
  }

  /// Deletes a category that nothing refers to. Anything in use must be
  /// archived instead, so history is never altered.
  Future<void> delete(String id) => _db.transaction(() async {
    if (await usageCount(id) > 0) {
      throw const FinanceException(
        'This category is in use. Archive it instead of deleting it.',
      );
    }
    await _db.audit('category', id, 'delete');
    await (_db.delete(_db.categories)..where((c) => c.id.equals(id))).go();
  });
}

final categoryRepositoryProvider = Provider(
  (ref) => CategoryRepository(ref.watch(appDatabaseProvider)),
);

/// All categories including archived ones (needed to label old transactions).
final allCategoriesProvider = StreamProvider<List<Category>>(
  (ref) =>
      ref.watch(categoryRepositoryProvider).watchAll(includeArchived: true),
);

/// Active categories in display order: each parent followed by its
/// subcategories (a subcategory is hidden when its parent is archived).
final categoriesProvider = Provider<List<Category>>(
  (ref) => CategoryTree(
    ref.watch(allCategoriesProvider).value ?? const [],
  ).ordered(),
);

final categoryTreeProvider = Provider<CategoryTree>(
  (ref) => CategoryTree(ref.watch(allCategoriesProvider).value ?? const []),
);
