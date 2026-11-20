import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';

/// Read-only dashboard queries. Only accounts flagged "include in totals"
/// and a single currency are counted, so figures are never mixed across
/// currencies.
class DashboardRepository {
  DashboardRepository(this._db);
  final AppDatabase _db;

  Expression<bool> _flow(
    $TransactionsTable t,
    DateTime from,
    DateTime to,
    String currencyCode,
  ) {
    final included = _db.selectOnly(_db.accounts)
      ..addColumns([_db.accounts.id])
      ..where(_db.accounts.includeInTotals.equals(true));
    return t.type.isIn(const ['income', 'expense']) &
        t.currencyCode.equals(currencyCode) &
        t.occurredAt.isBetweenValues(from, to) &
        t.accountId.isInQuery(included);
  }

  Stream<List<Transaction>> watchFlow(
    DateTime from,
    DateTime to,
    String currencyCode,
  ) => (_db.select(
    _db.transactions,
  )..where((t) => _flow(t, from, to, currencyCode))).watch();

  Stream<List<TransactionSplit>> watchSplits(
    DateTime from,
    DateTime to,
    String currencyCode,
  ) {
    final ids = _db.selectOnly(_db.transactions)
      ..addColumns([_db.transactions.id])
      ..where(_flow(_db.transactions, from, to, currencyCode));
    return (_db.select(
      _db.transactionSplits,
    )..where((s) => s.transactionId.isInQuery(ids))).watch();
  }

  Stream<List<Transaction>> watchRecent(int limit) =>
      (_db.select(_db.transactions)
            ..orderBy([
              (t) => OrderingTerm.desc(t.occurredAt),
              (t) => OrderingTerm.desc(t.createdAt),
            ])
            ..limit(limit))
          .watch();
}
