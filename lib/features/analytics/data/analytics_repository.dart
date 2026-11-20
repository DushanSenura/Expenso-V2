import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
import '../../financial_insights/domain/insights_engine.dart';

/// Read-only queries that feed reports and insights.
class AnalyticsRepository {
  AnalyticsRepository(this._db);
  final AppDatabase _db;

  Stream<List<Transaction>> watchAllTransactions() => (_db.select(
    _db.transactions,
  )..orderBy([(t) => OrderingTerm.asc(t.occurredAt)])).watch();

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

final allTransactionsProvider = StreamProvider<List<Transaction>>(
  (ref) => ref.watch(analyticsRepositoryProvider).watchAllTransactions(),
);

final allContributionsProvider = StreamProvider<List<GoalContribution>>(
  (ref) => ref.watch(analyticsRepositoryProvider).watchAllContributions(),
);

final priceChangesProvider = StreamProvider<List<PriceChange>>(
  (ref) => ref.watch(analyticsRepositoryProvider).watchPriceChanges(),
);
