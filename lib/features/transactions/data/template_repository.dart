import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/utils/ids.dart';

/// Quick transactions: saved starting points that pre-fill the entry form.
class TemplateRepository {
  TemplateRepository(this._db);
  final AppDatabase _db;

  Stream<List<TransactionTemplate>> watchAll() => (_db.select(
    _db.transactionTemplates,
  )..orderBy([(t) => OrderingTerm.asc(t.name)])).watch();

  Future<String> add({
    required String name,
    required String type,
    required String currencyCode,
    int? amountMinor,
    String? accountId,
    String? categoryId,
    String? merchant,
    String? description,
  }) async {
    final n = name.trim();
    if (n.isEmpty) throw const FinanceException('Give the quick entry a name.');
    if (type != 'income' && type != 'expense') {
      throw const FinanceException('Quick entries are for income or expenses.');
    }
    if (amountMinor != null && amountMinor <= 0) {
      throw const FinanceException('The amount must be greater than zero.');
    }
    final dup = await (_db.select(
      _db.transactionTemplates,
    )..where((t) => t.name.lower().equals(n.toLowerCase()))).get();
    if (dup.isNotEmpty) {
      throw const FinanceException(
        'A quick entry with that name already exists.',
      );
    }
    final id = newId();
    String? clean(String? s) =>
        (s == null || s.trim().isEmpty) ? null : s.trim();
    await _db
        .into(_db.transactionTemplates)
        .insert(
          TransactionTemplatesCompanion.insert(
            id: id,
            name: n,
            type: type,
            amountMinor: Value(amountMinor),
            currencyCode: currencyCode,
            accountId: Value(accountId),
            categoryId: Value(categoryId),
            merchant: Value(clean(merchant)),
            description: Value(clean(description)),
            createdAt: DateTime.now(),
          ),
        );
    return id;
  }

  Future<void> delete(String id) => (_db.delete(
    _db.transactionTemplates,
  )..where((t) => t.id.equals(id))).go();
}

final templateRepositoryProvider = Provider(
  (ref) => TemplateRepository(ref.watch(appDatabaseProvider)),
);

final templatesProvider = StreamProvider<List<TransactionTemplate>>(
  (ref) => ref.watch(templateRepositoryProvider).watchAll(),
);
