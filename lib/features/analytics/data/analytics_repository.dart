import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
import '../../financial_insights/domain/insights_engine.dart';
import '../domain/analytics_calculations.dart';
import '../domain/net_worth.dart';

/// Read-only queries that feed reports and insights.
class AnalyticsRepository {
  AnalyticsRepository(this._db);
  final AppDatabase _db;

  /// Ticks whenever any transaction changes. Lets expensive summaries
  /// re-run without keeping every row in memory.
  Stream<int> watchTransactionChanges() {
    var n = 0;
    return _db
        .customSelect('SELECT 1', readsFrom: {_db.transactions})
        .watch()
        .map((_) => ++n);
  }

  /// Per-account totals up to each date in [ats] (ascending), computed in
  /// SQLite in a single pass; see [Ledger].
  Future<Ledger> ledger(List<DateTime> ats) async {
    // Every transaction contributes to its source account and, for a
    // transfer, to its destination. Matches the rules in netWorthAt.
    const effects =
        'SELECT account_id AS acct, occurred_at AS at, '
        "CASE type WHEN 'income' THEN amount_minor "
        "WHEN 'expense' THEN -amount_minor "
        "WHEN 'transfer' THEN -amount_minor ELSE 0 END AS eff "
        'FROM transactions '
        'UNION ALL '
        'SELECT to_account_id, occurred_at, COALESCE(to_amount_minor, amount_minor) '
        "FROM transactions WHERE type = 'transfer' AND to_account_id IS NOT NULL";
    final sums = [
      for (var i = 0; i < ats.length; i++)
        'SUM(CASE WHEN at <= ? THEN eff ELSE 0 END) AS s$i',
    ].join(', ');
    final rows = await _db
        .customSelect(
          'SELECT acct, MIN(at) AS first_at${sums.isEmpty ? '' : ', $sums'} '
          'FROM ($effects) GROUP BY acct',
          variables: [for (final a in ats) Variable.withDateTime(a)],
          readsFrom: {_db.transactions},
        )
        .get();
    final first = <String, DateTime>{};
    final eff = <String, List<int>>{};
    DateTime? earliest;
    for (final r in rows) {
      final id = r.read<String>('acct');
      final f = r.read<DateTime>('first_at');
      first[id] = f;
      if (earliest == null || f.isBefore(earliest)) earliest = f;
      eff[id] = [for (var i = 0; i < ats.length; i++) r.read<int>('s$i')];
    }
    return Ledger(ats: ats, firstTx: first, effects: eff, earliest: earliest);
  }

  /// The oldest transaction date, or null when there are none.
  Future<DateTime?> earliestTransaction() async {
    final r = await _db
        .customSelect(
          'SELECT MIN(occurred_at) AS m FROM transactions',
          readsFrom: {_db.transactions},
        )
        .getSingle();
    return r.readNullable<DateTime>('m');
  }

  /// Income and expense per calendar month from [from]'s month to [to]'s
  /// month, in one currency; transfers are ignored. One indexed query per
  /// month, so the cost does not depend on how much older history exists.
  Future<List<MonthPoint>> monthlyTrend(
    DateTime from,
    DateTime to,
    String currencyCode,
  ) async {
    final out = <MonthPoint>[];
    var m = DateTime(from.year, from.month, 1);
    final end = DateTime(to.year, to.month, 1);
    while (!m.isAfter(end)) {
      final next = DateTime(m.year, m.month + 1, 1);
      final rows = await _db
          .customSelect(
            'SELECT type, SUM(amount_minor) AS s FROM transactions '
            "WHERE currency_code = ? AND type IN ('income','expense') "
            'AND occurred_at >= ? AND occurred_at < ? GROUP BY type',
            variables: [
              Variable.withString(currencyCode),
              Variable.withDateTime(m),
              Variable.withDateTime(next),
            ],
            readsFrom: {_db.transactions},
          )
          .get();
      final p = MonthPoint(m);
      for (final r in rows) {
        final v = r.read<int>('s');
        if (r.read<String>('type') == 'income') {
          p.income = v;
        } else {
          p.expense = v;
        }
      }
      out.add(p);
      m = next;
    }
    return out;
  }

  Stream<List<GoalContribution>> watchAllContributions() =>
      _db.select(_db.goalContributions).watch();

  /// Subscriptions whose latest recorded payment differs from the one before.
  Stream<List<PriceChange>> watchPriceChanges() {
    return _db
        .customSelect(
          'SELECT 1',
          readsFrom: {_db.obligationPayments, _db.subscriptions},
        )
        .watch()
        .asyncMap((_) async {
          final subs = await _db.select(_db.subscriptions).get();
          final out = <PriceChange>[];
          for (final s in subs) {
            final p =
                await (_db.select(_db.obligationPayments)
                      ..where(
                        (p) =>
                            p.kind.equals('subscription') &
                            p.obligationId.equals(s.id),
                      )
                      ..orderBy([(p) => OrderingTerm.desc(p.dueDate)])
                      ..limit(2))
                    .get();
            if (p.length == 2 && p[0].amountMinor != p[1].amountMinor) {
              out.add(PriceChange(s.name, p[1].amountMinor, p[0].amountMinor));
            }
          }
          return out;
        });
  }
}

final analyticsRepositoryProvider = Provider(
  (ref) => AnalyticsRepository(ref.watch(appDatabaseProvider)),
);

/// Counts transaction changes; summaries below depend on it to refresh.
final transactionChangesProvider = StreamProvider<int>(
  (ref) => ref.watch(analyticsRepositoryProvider).watchTransactionChanges(),
);

/// Net-worth totals at every month-end of the last 12 months plus now, from
/// the database, never from the full transaction list.
final netWorthLedgerProvider = FutureProvider.autoDispose<Ledger>((ref) async {
  ref.watch(transactionChangesProvider);
  final repo = ref.watch(analyticsRepositoryProvider);
  final now = DateTime.now();
  var earliest = await repo.earliestTransaction() ?? now;
  if (!earliest.isBefore(now)) earliest = now; // future-dated only
  final histFrom = DateTime(earliest.year, earliest.month, 1);
  final minFrom = DateTime(now.year, now.month - 11, 1);
  final ats = netWorthDates(
    histFrom.isBefore(minFrom) ? minFrom : histFrom,
    now,
  );
  return repo.ledger(ats);
});

final allContributionsProvider = StreamProvider<List<GoalContribution>>(
  (ref) => ref.watch(analyticsRepositoryProvider).watchAllContributions(),
);

final priceChangesProvider = StreamProvider<List<PriceChange>>(
  (ref) => ref.watch(analyticsRepositoryProvider).watchPriceChanges(),
);

/// Income and expense for each of the last six months in [currencyCode].
final sixMonthTrendProvider = FutureProvider.autoDispose
    .family<List<MonthPoint>, String>((ref, currencyCode) {
      ref.watch(transactionChangesProvider);
      final now = DateTime.now();
      return ref
          .watch(analyticsRepositoryProvider)
          .monthlyTrend(
            DateTime(now.year, now.month - 5, 1),
            now,
            currencyCode,
          );
    });
