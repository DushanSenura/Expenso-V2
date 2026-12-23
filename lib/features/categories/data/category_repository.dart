import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/utils/ids.dart';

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
  }) async {
    final n = name.trim();
    if (n.isEmpty) throw const FinanceException('Enter a category name.');
    final dup =
        await (_db.select(_db.categories)..where(
              (c) =>
                  c.name.lower().equals(n.toLowerCase()) & c.kind.equals(kind),
            ))
            .get();
    if (dup.isNotEmpty) {
      throw const FinanceException('That category already exists.');
    }
    final id = newId();
    await _db.transaction(() async {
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
  }) async {
    final n = name.trim();
    if (n.isEmpty) throw const FinanceException('Enter a category name.');
    await _db.transaction(() async {
      final current = await (_db.select(
        _db.categories,
      )..where((c) => c.id.equals(id))).getSingle();
      final dup =
          await (_db.select(_db.categories)..where(
                (c) =>
                    c.name.lower().equals(n.toLowerCase()) &
                    c.kind.equals(current.kind) &
                    c.id.equals(id).not(),
              ))
              .get();
      if (dup.isNotEmpty) {
        throw const FinanceException('That category already exists.');
      }
      await (_db.update(_db.categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(
          name: Value(n),
          colorValue: Value(color),
          iconKey: Value(iconKey),
        ),
      );
      await _db.audit('category', id, 'update');
    });
  }

  /// Archive instead of delete so historical transactions keep their category.
  Future<void> setArchived(String id, bool archived) =>
      _db.transaction(() async {
        await (_db.update(_db.categories)..where((c) => c.id.equals(id))).write(
          CategoriesCompanion(isArchived: Value(archived)),
        );
        await _db.audit('category', id, archived ? 'archive' : 'unarchive');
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

final categoriesProvider = Provider<List<Category>>(
  (ref) => (ref.watch(allCategoriesProvider).value ?? const [])
      .where((c) => !c.isArchived)
      .toList(),
);
