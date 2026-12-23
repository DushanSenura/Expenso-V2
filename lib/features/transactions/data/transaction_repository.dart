import '../../bills/data/payment_rollback.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/utils/ids.dart';
import '../../savings_automation/data/automation_service.dart';
import '../../merchants/data/merchant_repository.dart';
import '../../../core/database/sql_text.dart';
import '../domain/transaction_input.dart';

class TransactionRepository {
  TransactionRepository(this._db, {this.onAdded});
  final AppDatabase _db;

  /// Runs after a transaction has been committed (e.g. savings automation).
  /// A failure here never undoes or hides the saved transaction.
  final Future<void> Function(String id)? onAdded;

  Future<String> add(TransactionInput input) async {
    final id = newId();
    await _db.transaction(() async {
      await _write(id, input, createdAt: DateTime.now());
      await _db.audit('transaction', id, 'create', input.type);
    });
    try {
      await onAdded?.call(id);
    } catch (_) {
      // Reconciliation on next launch picks up anything missed.
    }
    return id;
  }

  Future<void> update(String id, TransactionInput input) async {
    await _db.transaction(() async {
      final old = await (_db.select(
        _db.transactions,
      )..where((t) => t.id.equals(id))).getSingle();
      await _deleteRows(id);
      await _write(id, input, createdAt: old.createdAt);
      await _db.audit('transaction', id, 'update', input.type);
    });
  }

  /// Deletes and returns a snapshot that [restore] can put back (undo).
  Future<TransactionDetail> delete(String id) async {
    late TransactionDetail snapshot;
    await _db.transaction(() async {
      final base = await getDetail(id);
      // A bill payment or auto-posted occurrence must not outlive the money
      // movement it describes: the bill becomes unpaid again and the
      // occurrence returns to "pending" so the user can confirm or skip it.
      final payments = await (_db.select(
        _db.obligationPayments,
      )..where((p) => p.transactionId.equals(id))).get();
      final occurrences = await (_db.select(
        _db.recurringOccurrences,
      )..where((o) => o.transactionId.equals(id))).get();
      // A savings suggestion that is still waiting for approval must not
      // outlive the income it was based on. Applied ones stay: that money was
      // deliberately earmarked.
      final allocations =
          await (_db.select(_db.ruleAllocations)..where(
                (a) => a.sourceKey.equals(id) & a.status.equals('pending'),
              ))
              .get();
      final rollbacks = await rollBackDueDates(_db, payments);
      snapshot = TransactionDetail(
        base.tx,
        base.splits,
        base.tagIds,
        base.tagNames,
        payments: payments,
        occurrences: occurrences,
        dueRollbacks: rollbacks,
        allocations: allocations,
      );
      await (_db.delete(_db.ruleAllocations)
            ..where((a) => a.sourceKey.equals(id) & a.status.equals('pending')))
          .go();
      await (_db.delete(
        _db.obligationPayments,
      )..where((p) => p.transactionId.equals(id))).go();
      await (_db.update(
        _db.recurringOccurrences,
      )..where((o) => o.transactionId.equals(id))).write(
        const RecurringOccurrencesCompanion(
          status: Value('pending'),
          transactionId: Value(null),
        ),
      );
      await _deleteRows(id);
      await _db.audit('transaction', id, 'delete', snapshot.tx.type);
    });
    return snapshot;
  }

  Future<void> restore(TransactionDetail d) async {
    await _db.transaction(() async {
      await _db.into(_db.transactions).insert(d.tx);
      for (final s in d.splits) {
        await _db.into(_db.transactionSplits).insert(s);
      }
      for (final tagId in d.tagIds) {
        await _db
            .into(_db.transactionTags)
            .insert(
              TransactionTagsCompanion.insert(
                transactionId: d.tx.id,
                tagId: tagId,
              ),
            );
      }
      for (final p in d.payments) {
        await _db.into(_db.obligationPayments).insert(p);
      }
      for (final o in d.occurrences) {
        await (_db.update(
          _db.recurringOccurrences,
        )..where((x) => x.id.equals(o.id))).write(
          RecurringOccurrencesCompanion(
            status: Value(o.status),
            transactionId: Value(d.tx.id),
          ),
        );
      }
      await reapplyDueDates(_db, d.dueRollbacks);
      for (final a in d.allocations) {
        await _db.into(_db.ruleAllocations).insert(a);
      }
      await _db.audit('transaction', d.tx.id, 'restore', d.tx.type);
    });
  }

  Future<void> _deleteRows(String id) async {
    await (_db.delete(
      _db.transactionSplits,
    )..where((s) => s.transactionId.equals(id))).go();
    await (_db.delete(
      _db.transactionTags,
    )..where((s) => s.transactionId.equals(id))).go();
    await (_db.delete(_db.transactions)..where((t) => t.id.equals(id))).go();
  }

  /// Validates and inserts. Must run inside a DB transaction.
  Future<void> _write(
    String id,
    TransactionInput i, {
    required DateTime createdAt,
  }) async {
    final from = await (_db.select(
      _db.accounts,
    )..where((a) => a.id.equals(i.accountId))).getSingleOrNull();
    if (from == null) throw const FinanceException('Choose an account.');
    if (from.isArchived) {
      throw const FinanceException('That account is archived.');
    }
    Account? to;
    if (i.toAccountId != null) {
      to = await (_db.select(
        _db.accounts,
      )..where((a) => a.id.equals(i.toAccountId!))).getSingleOrNull();
      if (to != null && to.isArchived) {
        throw const FinanceException('The destination account is archived.');
      }
    }
    i.validate(from: from, to: to);
    await _checkCategoryKinds(i);

    final now = DateTime.now();
    final merchant = i.type == TxType.transfer
        ? null
        : await ensureMerchant(_db, i.merchant);
    await _db
        .into(_db.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: id,
            type: i.type,
            amountMinor: i.amountMinor,
            currencyCode: i.currencyCode,
            accountId: i.accountId,
            toAccountId: Value(i.toAccountId),
            toAmountMinor: Value(i.toAmountMinor),
            categoryId: Value(i.categoryId),
            merchant: Value(merchant),
            description: Value(_clean(i.description)),
            notes: Value(_clean(i.notes)),
            receiptFile: Value(i.receiptFile),
            occurredAt: i.occurredAt,
            createdAt: createdAt,
            updatedAt: now,
          ),
        );
    for (final s in i.splits) {
      await _db
          .into(_db.transactionSplits)
          .insert(
            TransactionSplitsCompanion.insert(
              id: newId(),
              transactionId: id,
              categoryId: s.categoryId,
              amountMinor: s.amountMinor,
            ),
          );
    }
    for (final name
        in i.tags.map((t) => t.trim()).where((t) => t.isNotEmpty).toSet()) {
      final tagId = await _tagId(name);
      await _db
          .into(_db.transactionTags)
          .insert(
            TransactionTagsCompanion.insert(transactionId: id, tagId: tagId),
            mode: InsertMode.insertOrIgnore,
          );
    }
  }

  Future<void> _checkCategoryKinds(TransactionInput i) async {
    final ids = {?i.categoryId, ...i.splits.map((s) => s.categoryId)};
    if (ids.isEmpty) return;
    final cats = await (_db.select(
      _db.categories,
    )..where((c) => c.id.isIn(ids))).get();
    if (cats.length != ids.length) {
      throw const FinanceException('Unknown category.');
    }
    if (cats.any((c) => c.kind != i.type)) {
      throw FinanceException('Category does not match an ${i.type}.');
    }
  }

  String? _clean(String? s) {
    final t = s?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  Future<String> _tagId(String name) async {
    final existing =
        await (_db.select(_db.tags)
              ..where((t) => t.name.lower().equals(name.toLowerCase())))
            .getSingleOrNull();
    if (existing != null) {
      if (existing.isArchived) {
        await (_db.update(_db.tags)..where((t) => t.id.equals(existing.id)))
            .write(const TagsCompanion(isArchived: Value(false)));
      }
      return existing.id;
    }
    final id = newId();
    await _db.into(_db.tags).insert(TagsCompanion.insert(id: id, name: name));
    return id;
  }

  Future<TransactionDetail> getDetail(String id) async {
    final tx = await (_db.select(
      _db.transactions,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (tx == null) throw const FinanceException('Transaction not found.');
    final splits = await (_db.select(
      _db.transactionSplits,
    )..where((s) => s.transactionId.equals(id))).get();
    final tagRows = await (_db.select(_db.tags).join([
      innerJoin(
        _db.transactionTags,
        _db.transactionTags.tagId.equalsExp(_db.tags.id),
      ),
    ])..where(_db.transactionTags.transactionId.equals(id))).get();
    final tags = tagRows.map((r) => r.readTable(_db.tags)).toList();
    return TransactionDetail(
      tx,
      splits,
      tags.map((t) => t.id).toList(),
      tags.map((t) => t.name).toList(),
    );
  }

  Stream<List<Transaction>> watch(TransactionFilter f, {int limit = 50}) {
    final q = _db.select(_db.transactions)
      ..orderBy([
        (t) => OrderingTerm.desc(t.occurredAt),
        (t) => OrderingTerm.desc(t.createdAt),
      ])
      ..limit(limit);
    q.where((t) => _where(t, f));
    return q.watch();
  }

  Expression<bool> _where($TransactionsTable t, TransactionFilter f) {
    final c = <Expression<bool>>[];
    final text = f.query.trim();
    if (text.isNotEmpty) {
      c.add(
        containsText(t.description, text) |
            containsText(t.merchant, text) |
            containsText(t.notes, text),
      );
    }
    if (f.merchants.isNotEmpty) {
      c.add(t.merchant.lower().isIn(f.merchants.map((m) => m.toLowerCase())));
    }
    if (f.types.isNotEmpty) c.add(t.type.isIn(f.types));
    if (f.accountIds.isNotEmpty) {
      c.add(t.accountId.isIn(f.accountIds) | t.toAccountId.isIn(f.accountIds));
    }
    if (f.categoryIds.isNotEmpty) {
      // Choosing a parent category also matches its subcategories.
      Expression<bool> inCategories(GeneratedColumn<String> col) {
        final kids = _db.selectOnly(_db.categories)
          ..addColumns([_db.categories.id])
          ..where(_db.categories.parentId.isIn(f.categoryIds));
        return col.isIn(f.categoryIds) | col.isInQuery(kids);
      }

      final sub = _db.selectOnly(_db.transactionSplits)
        ..addColumns([_db.transactionSplits.transactionId])
        ..where(inCategories(_db.transactionSplits.categoryId));
      c.add(inCategories(t.categoryId) | t.id.isInQuery(sub));
    }
    if (f.tagIds.isNotEmpty) {
      if (f.tagMatchAll) {
        for (final id in f.tagIds) {
          final sub = _db.selectOnly(_db.transactionTags)
            ..addColumns([_db.transactionTags.transactionId])
            ..where(_db.transactionTags.tagId.equals(id));
          c.add(t.id.isInQuery(sub));
        }
      } else {
        final sub = _db.selectOnly(_db.transactionTags)
          ..addColumns([_db.transactionTags.transactionId])
          ..where(_db.transactionTags.tagId.isIn(f.tagIds));
        c.add(t.id.isInQuery(sub));
      }
    }
    if (f.from != null) c.add(t.occurredAt.isBiggerOrEqualValue(f.from!));
    if (f.to != null) c.add(t.occurredAt.isSmallerOrEqualValue(f.to!));
    if (f.minMinor != null) {
      c.add(t.amountMinor.isBiggerOrEqualValue(f.minMinor!));
    }
    if (f.maxMinor != null) {
      c.add(t.amountMinor.isSmallerOrEqualValue(f.maxMinor!));
    }
    if (c.isEmpty) return const Constant(true);
    return c.reduce((a, b) => a & b);
  }

  /// Every transaction matching [f] (no paging), with splits and tags, newest
  /// first. For exports.
  Future<List<TransactionDetail>> fetchAll(TransactionFilter f) async {
    final q = _db.select(_db.transactions)
      ..orderBy([
        (t) => OrderingTerm.desc(t.occurredAt),
        (t) => OrderingTerm.desc(t.createdAt),
      ]);
    q.where((t) => _where(t, f));
    final txs = await q.get();
    final splitsBy = <String, List<TransactionSplit>>{};
    final tagsBy = <String, List<Tag>>{};
    for (var i = 0; i < txs.length; i += 500) {
      final ids = txs.skip(i).take(500).map((t) => t.id).toList();
      for (final s in await (_db.select(
        _db.transactionSplits,
      )..where((s) => s.transactionId.isIn(ids))).get()) {
        (splitsBy[s.transactionId] ??= []).add(s);
      }
      final rows = await (_db.select(_db.tags).join([
        innerJoin(
          _db.transactionTags,
          _db.transactionTags.tagId.equalsExp(_db.tags.id),
        ),
      ])..where(_db.transactionTags.transactionId.isIn(ids))).get();
      for (final r in rows) {
        (tagsBy[r.readTable(_db.transactionTags).transactionId] ??= []).add(
          r.readTable(_db.tags),
        );
      }
    }
    return [
      for (final t in txs)
        TransactionDetail(
          t,
          splitsBy[t.id] ?? const [],
          [for (final g in tagsBy[t.id] ?? const <Tag>[]) g.id],
          [for (final g in tagsBy[t.id] ?? const <Tag>[]) g.name],
        ),
    ];
  }

  Stream<List<Tag>> watchTags() => (_db.select(
    _db.tags,
  )..orderBy([(t) => OrderingTerm.asc(t.name)])).watch();

  /// Active directory merchants, most recently used first, for suggestions.
  Future<List<String>> recentMerchants({int limit = 30}) async {
    final rows = await _db
        .customSelect(
          'SELECT m.name AS name FROM merchants m LEFT JOIN ('
          'SELECT LOWER(TRIM(merchant)) AS k, MAX(occurred_at) AS last '
          'FROM transactions WHERE merchant IS NOT NULL GROUP BY 1) t '
          'ON t.k = LOWER(m.name) WHERE m.is_archived = 0 '
          'ORDER BY t.last IS NULL, t.last DESC, m.name LIMIT ?',
          variables: [Variable.withInt(limit)],
          readsFrom: {_db.transactions, _db.merchants},
        )
        .get();
    return rows.map((r) => r.read<String>('name')).toList();
  }
}

final transactionRepositoryProvider = Provider(
  (ref) => TransactionRepository(
    ref.watch(appDatabaseProvider),
    onAdded: ref.watch(automationServiceProvider).processTransaction,
  ),
);

final tagsProvider = StreamProvider<List<Tag>>(
  (ref) => ref.watch(transactionRepositoryProvider).watchTags(),
);

final merchantSuggestionsProvider = FutureProvider.autoDispose<List<String>>(
  (ref) => ref.watch(transactionRepositoryProvider).recentMerchants(),
);

final transactionDetailProvider = FutureProvider.autoDispose
    .family<TransactionDetail, String>(
      (ref, id) => ref.watch(transactionRepositoryProvider).getDetail(id),
    );
