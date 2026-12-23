import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/utils/ids.dart';

/// A directory entry with its usage statistics.
class MerchantSummary {
  const MerchantSummary({
    required this.merchant,
    required this.transactionCount,
    required this.lastAt,
    required this.spentByCurrency,
  });

  final Merchant merchant;

  /// Every transaction that names this merchant (income and expense).
  final int transactionCount;
  final DateTime? lastAt;

  /// Expense totals in minor units, per currency (currencies are never mixed).
  final Map<String, int> spentByCurrency;

  int spentIn(String currencyCode) => spentByCurrency[currencyCode] ?? 0;
}

/// One calendar month of spending at a merchant (single currency).
class MerchantMonth {
  const MerchantMonth(this.month, this.spentMinor);
  final DateTime month;
  final int spentMinor;
}

String? cleanMerchantName(String? raw) {
  final t = raw?.trim().replaceAll(RegExp(r'\s+'), ' ');
  return t == null || t.isEmpty ? null : t;
}

/// Returns the directory spelling for [raw], creating the entry if needed (and
/// un-archiving one that is used again). Call inside the DB transaction that
/// saves the transaction using it.
Future<String?> ensureMerchant(AppDatabase db, String? raw) async {
  final name = cleanMerchantName(raw);
  if (name == null) return null;
  final existing = await (db.select(
    db.merchants,
  )..where((m) => m.name.lower().equals(name.toLowerCase()))).getSingleOrNull();
  if (existing != null) {
    if (existing.isArchived) {
      await (db.update(db.merchants)..where((m) => m.id.equals(existing.id)))
          .write(const MerchantsCompanion(isArchived: Value(false)));
    }
    return existing.name;
  }
  final id = newId();
  await db
      .into(db.merchants)
      .insert(
        MerchantsCompanion.insert(
          id: id,
          name: name,
          createdAt: DateTime.now(),
        ),
      );
  await db.audit('merchant', id, 'create');
  return name;
}

class MerchantRepository {
  MerchantRepository(this._db);
  final AppDatabase _db;

  /// Live directory with per-merchant statistics. Archived entries only when
  /// [includeArchived]. Optional [query] matches name, case-insensitively.
  Stream<List<MerchantSummary>> watchDirectory({
    bool includeArchived = false,
    String query = '',
  }) async* {
    await _db.backfillMerchants(); // picks up data restored from old backups
    final q = query.trim().toLowerCase();
    yield* _db
        .customSelect(
          // Aggregate once, then join the small result: joining the
          // transactions directly on LOWER(TRIM(..)) would scan them per merchant.
          'SELECT m.id AS id, t.n AS n, t.last AS last, t.cur AS cur, '
          't.spent AS spent FROM merchants m LEFT JOIN ('
          'SELECT LOWER(TRIM(merchant)) AS k, currency_code AS cur, '
          'COUNT(*) AS n, MAX(occurred_at) AS last, '
          "SUM(CASE WHEN type = 'expense' THEN amount_minor ELSE 0 END) "
          'AS spent FROM transactions WHERE merchant IS NOT NULL '
          'GROUP BY k, currency_code) t ON t.k = LOWER(m.name)',
          readsFrom: {_db.merchants, _db.transactions},
        )
        .watch()
        .asyncMap((rows) async {
          final merchants = {
            for (final m in await _db.select(_db.merchants).get()) m.id: m,
          };
          final count = <String, int>{};
          final last = <String, DateTime>{};
          final spent = <String, Map<String, int>>{};
          for (final r in rows) {
            final id = r.read<String>('id');
            count[id] = (count[id] ?? 0) + (r.read<int?>('n') ?? 0);
            final l = r.read<DateTime?>('last');
            if (l != null && (last[id] == null || l.isAfter(last[id]!))) {
              last[id] = l;
            }
            final cur = r.read<String?>('cur');
            final s = r.read<int?>('spent') ?? 0;
            if (cur != null && s > 0) {
              (spent[id] ??= {})[cur] = s;
            }
          }
          final out =
              [
                for (final m in merchants.values)
                  if ((includeArchived || !m.isArchived) &&
                      (q.isEmpty || m.name.toLowerCase().contains(q)))
                    MerchantSummary(
                      merchant: m,
                      transactionCount: count[m.id] ?? 0,
                      lastAt: last[m.id],
                      spentByCurrency: spent[m.id] ?? const {},
                    ),
              ]..sort(
                (a, b) => a.merchant.name.toLowerCase().compareTo(
                  b.merchant.name.toLowerCase(),
                ),
              );
          return out;
        });
  }

  Stream<MerchantSummary?> watchOne(String id) => watchDirectory(
    includeArchived: true,
  ).map((l) => l.where((s) => s.merchant.id == id).firstOrNull);

  Future<String> create(String name, {String? defaultCategoryId}) async {
    final n = cleanMerchantName(name);
    if (n == null) throw const FinanceException('Enter a merchant name.');
    await _checkCategory(defaultCategoryId);
    final id = newId();
    await _db.transaction(() async {
      await _assertNameFree(n, exceptId: null);
      await _db
          .into(_db.merchants)
          .insert(
            MerchantsCompanion.insert(
              id: id,
              name: n,
              defaultCategoryId: Value(defaultCategoryId),
              createdAt: DateTime.now(),
            ),
          );
      await _db.audit('merchant', id, 'create');
    });
    return id;
  }

  /// Renames and/or changes the default category. A rename rewrites the
  /// merchant text on transactions, quick entries and recurring rules in the
  /// same database transaction, so the directory and history never disagree.
  Future<void> update(
    String id, {
    required String name,
    String? defaultCategoryId,
  }) async {
    final n = cleanMerchantName(name);
    if (n == null) throw const FinanceException('Enter a merchant name.');
    await _checkCategory(defaultCategoryId);
    await _db.transaction(() async {
      final current = await (_db.select(
        _db.merchants,
      )..where((m) => m.id.equals(id))).getSingle();
      await _assertNameFree(n, exceptId: id);
      if (n != current.name) {
        final old = current.name.toLowerCase();
        for (final table in const [
          'transactions',
          'transaction_templates',
          'recurring_rules',
        ]) {
          await _db.customStatement(
            'UPDATE "$table" SET merchant = ? WHERE LOWER(TRIM(merchant)) = ?',
            [n, old],
          );
        }
        _db.markTablesUpdated({
          _db.transactions,
          _db.transactionTemplates,
          _db.recurringRules,
        });
      }
      await (_db.update(_db.merchants)..where((m) => m.id.equals(id))).write(
        MerchantsCompanion(
          name: Value(n),
          defaultCategoryId: Value(defaultCategoryId),
        ),
      );
      await _db.audit('merchant', id, n != current.name ? 'rename' : 'update');
    });
  }

  Future<void> setArchived(String id, bool archived) =>
      _db.transaction(() async {
        await (_db.update(_db.merchants)..where((m) => m.id.equals(id))).write(
          MerchantsCompanion(isArchived: Value(archived)),
        );
        await _db.audit('merchant', id, archived ? 'archive' : 'unarchive');
      });

  /// Permanently removes a merchant that nothing refers to. One that has
  /// history can only be archived, so past records are never altered.
  Future<void> delete(String id) async {
    await _db.transaction(() async {
      final m = await (_db.select(
        _db.merchants,
      )..where((x) => x.id.equals(id))).getSingle();
      final key = m.name.toLowerCase();
      for (final table in const [
        'transactions',
        'transaction_templates',
        'recurring_rules',
      ]) {
        final r = await _db
            .customSelect(
              'SELECT COUNT(*) AS c FROM "$table" '
              'WHERE LOWER(TRIM(merchant)) = ?',
              variables: [Variable.withString(key)],
            )
            .getSingle();
        if (r.read<int>('c') > 0) {
          throw const FinanceException(
            'This merchant is used by existing records, so it can only be '
            'archived. Your history is kept as it is.',
          );
        }
      }
      await (_db.delete(_db.merchants)..where((x) => x.id.equals(id))).go();
      await _db.audit('merchant', id, 'delete');
    });
  }

  /// Expense totals for the last [months] calendar months in [currencyCode].
  Future<List<MerchantMonth>> monthlySpend(
    String name,
    String currencyCode, {
    int months = 6,
    DateTime? now,
  }) async {
    final n = now ?? DateTime.now();
    final first = DateTime(n.year, n.month - (months - 1), 1);
    final txs =
        await (_db.select(_db.transactions)..where(
              (t) =>
                  t.merchant.lower().equals(name.toLowerCase()) &
                  t.type.equals('expense') &
                  t.currencyCode.equals(currencyCode) &
                  t.occurredAt.isBiggerOrEqualValue(first),
            ))
            .get();
    final totals = <DateTime, int>{
      for (var i = 0; i < months; i++) DateTime(first.year, first.month + i): 0,
    };
    for (final t in txs) {
      final k = DateTime(t.occurredAt.year, t.occurredAt.month);
      if (totals.containsKey(k)) totals[k] = totals[k]! + t.amountMinor;
    }
    return [for (final e in totals.entries) MerchantMonth(e.key, e.value)];
  }

  /// Default categories by lower-cased merchant name, for prefilling forms.
  Future<Map<String, String>> defaultCategories() async {
    final rows = await (_db.select(
      _db.merchants,
    )..where((m) => m.defaultCategoryId.isNotNull())).get();
    return {for (final m in rows) m.name.toLowerCase(): m.defaultCategoryId!};
  }

  Future<void> _assertNameFree(String name, {required String? exceptId}) async {
    final dup = await (_db.select(
      _db.merchants,
    )..where((m) => m.name.lower().equals(name.toLowerCase()))).get();
    if (dup.any((m) => m.id != exceptId)) {
      throw const FinanceException('A merchant with that name already exists.');
    }
  }

  Future<void> _checkCategory(String? categoryId) async {
    if (categoryId == null) return;
    final c = await (_db.select(
      _db.categories,
    )..where((x) => x.id.equals(categoryId))).getSingleOrNull();
    if (c == null) {
      throw const FinanceException('That category no longer exists.');
    }
  }
}

final merchantRepositoryProvider = Provider(
  (ref) => MerchantRepository(ref.watch(appDatabaseProvider)),
);

final merchantDirectoryProvider = StreamProvider.autoDispose
    .family<List<MerchantSummary>, ({String query, bool archived})>(
      (ref, a) => ref
          .watch(merchantRepositoryProvider)
          .watchDirectory(includeArchived: a.archived, query: a.query),
    );

final merchantProvider = StreamProvider.autoDispose
    .family<MerchantSummary?, String>(
      (ref, id) => ref.watch(merchantRepositoryProvider).watchOne(id),
    );

final merchantDefaultsProvider =
    FutureProvider.autoDispose<Map<String, String>>(
      (ref) => ref.watch(merchantRepositoryProvider).defaultCategories(),
    );
