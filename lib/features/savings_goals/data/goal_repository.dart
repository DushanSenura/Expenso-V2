import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/money/money.dart';
import '../../../core/utils/ids.dart';
import '../../accounts/data/account_repository.dart';

class GoalWithSaved {
  const GoalWithSaved(this.goal, this.savedMinor);
  final SavingsGoal goal;
  final int savedMinor;
  Currency get currency => Currency.byCode(goal.currencyCode);
  Money get saved => Money(savedMinor, currency);
  Money get target => Money(goal.targetMinor, currency);
  double get ratio => (savedMinor / goal.targetMinor).clamp(0, 1).toDouble();
  bool get completed => savedMinor >= goal.targetMinor;
}

/// Goal funding is an internal allocation (an earmark), never income or
/// spending, and it does not move money between accounts. Account balances
/// and net worth are therefore unchanged by contributions and withdrawals.
class GoalRepository {
  GoalRepository(this._db, this._accounts);
  final AppDatabase _db;
  final AccountRepository _accounts;

  static const _savedSql = '''
SELECT g.*, COALESCE((SELECT SUM(c.amount_minor) FROM goal_contributions c
                      WHERE c.goal_id = g.id), 0) AS saved_minor
FROM savings_goals g
''';

  Stream<List<GoalWithSaved>> watchAll({bool includeArchived = false}) => _db
      .customSelect(
        '$_savedSql ${includeArchived ? '' : 'WHERE g.is_archived = 0'} ORDER BY g.created_at',
        readsFrom: {_db.savingsGoals, _db.goalContributions},
      )
      .watch()
      .map(
        (rows) => [
          for (final r in rows)
            GoalWithSaved(
              _db.savingsGoals.map(r.data),
              r.read<int>('saved_minor'),
            ),
        ],
      );

  Stream<GoalWithSaved?> watchOne(String id) => watchAll(
    includeArchived: true,
  ).map((l) => l.where((g) => g.goal.id == id).firstOrNull);

  Stream<List<GoalContribution>> watchContributions(String goalId) =>
      (_db.select(_db.goalContributions)
            ..where((c) => c.goalId.equals(goalId))
            ..orderBy([(c) => OrderingTerm.desc(c.occurredAt)]))
          .watch();

  Future<int> savedFor(String goalId) async {
    final r = await _db
        .customSelect(
          'SELECT COALESCE(SUM(amount_minor),0) AS s FROM goal_contributions WHERE goal_id = ?',
          variables: [Variable.withString(goalId)],
        )
        .getSingle();
    return r.read<int>('s');
  }

  Future<String> create({
    required String name,
    required int targetMinor,
    required String currencyCode,
    DateTime? deadline,
    String? accountId,
    String iconKey = 'other',
  }) async {
    await _validate(name, targetMinor, currencyCode, accountId);
    final id = newId();
    final now = DateTime.now();
    await _db.transaction(() async {
      await _db
          .into(_db.savingsGoals)
          .insert(
            SavingsGoalsCompanion.insert(
              id: id,
              name: name.trim(),
              targetMinor: targetMinor,
              currencyCode: currencyCode,
              deadline: Value(deadline),
              accountId: Value(accountId),
              iconKey: Value(iconKey),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await _db.audit('goal', id, 'create');
    });
    return id;
  }

  Future<void> update(
    String id, {
    required String name,
    required int targetMinor,
    DateTime? deadline,
    String? accountId,
    String iconKey = 'other',
  }) async {
    final g = await (_db.select(
      _db.savingsGoals,
    )..where((g) => g.id.equals(id))).getSingle();
    await _validate(name, targetMinor, g.currencyCode, accountId);
    await _db.transaction(() async {
      await (_db.update(_db.savingsGoals)..where((x) => x.id.equals(id))).write(
        SavingsGoalsCompanion(
          name: Value(name.trim()),
          targetMinor: Value(targetMinor),
          deadline: Value(deadline),
          accountId: Value(accountId),
          iconKey: Value(iconKey),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _db.audit('goal', id, 'update');
    });
  }

  Future<void> setArchived(String id, bool archived) async {
    await _db.transaction(() async {
      await (_db.update(_db.savingsGoals)..where((g) => g.id.equals(id))).write(
        SavingsGoalsCompanion(
          isArchived: Value(archived),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _db.audit('goal', id, archived ? 'archive' : 'unarchive');
    });
  }

  Future<void> _validate(
    String name,
    int target,
    String currency,
    String? accountId,
  ) async {
    if (name.trim().isEmpty) throw const FinanceException('Enter a goal name.');
    if (target <= 0) {
      throw const FinanceException('The target must be greater than zero.');
    }
    if (accountId != null) {
      final a = await (_db.select(
        _db.accounts,
      )..where((a) => a.id.equals(accountId))).getSingleOrNull();
      if (a == null) throw const FinanceException('Unknown funding account.');
      if (a.currencyCode != currency) {
        throw const FinanceException(
          'The funding account must use the goal currency.',
        );
      }
    }
  }

  /// Adds a contribution (positive [amountMinor]) or withdrawal (negative).
  /// Must be called with a goal-currency amount. Manual contributions to a
  /// goal with a funding account cannot exceed that account's unallocated
  /// balance; withdrawals cannot exceed what the goal holds.
  Future<String> addEntry(
    String goalId,
    int amountMinor, {
    String source = 'manual',
    String? note,
    DateTime? at,
    bool enforceAccountLimit = true,
  }) async {
    if (amountMinor == 0) throw const FinanceException('Enter an amount.');
    final id = newId();
    await _db.transaction(() async {
      final g = await (_db.select(
        _db.savingsGoals,
      )..where((g) => g.id.equals(goalId))).getSingleOrNull();
      if (g == null) throw const FinanceException('Goal not found.');
      if (g.isArchived) throw const FinanceException('That goal is archived.');
      final saved = await savedFor(goalId);
      if (amountMinor < 0 && saved + amountMinor < 0) {
        throw const FinanceException('You cannot withdraw more than is saved.');
      }
      if (amountMinor > 0 && enforceAccountLimit && g.accountId != null) {
        final free = await unallocated(g.accountId!);
        if (amountMinor > free) {
          throw FinanceException(
            'Only ${Money(free < 0 ? 0 : free, Currency.byCode(g.currencyCode)).format()} '
            'of that account is not already set aside for goals.',
          );
        }
      }
      await _db
          .into(_db.goalContributions)
          .insert(
            GoalContributionsCompanion.insert(
              id: id,
              goalId: goalId,
              amountMinor: amountMinor,
              source: Value(source),
              note: Value(note?.trim().isEmpty ?? true ? null : note!.trim()),
              occurredAt: at ?? DateTime.now(),
              createdAt: DateTime.now(),
            ),
          );
      await _db.audit(
        'goal',
        goalId,
        amountMinor > 0 ? 'contribute' : 'withdraw',
        '$source $amountMinor',
      );
    });
    return id;
  }

  /// Account balance not yet earmarked for any (active or archived) goal.
  Future<int> unallocated(String accountId) async {
    final accts = await _accounts.watchAll(includeArchived: true).first;
    final bal = accts.firstWhere((a) => a.account.id == accountId).balanceMinor;
    final r = await _db
        .customSelect(
          'SELECT COALESCE(SUM(c.amount_minor),0) AS s FROM goal_contributions c '
          'JOIN savings_goals g ON g.id = c.goal_id WHERE g.account_id = ?',
          variables: [Variable.withString(accountId)],
        )
        .getSingle();
    return bal - r.read<int>('s');
  }
}

final goalRepositoryProvider = Provider(
  (ref) => GoalRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(accountRepositoryProvider),
  ),
);

final goalsProvider = StreamProvider<List<GoalWithSaved>>(
  (ref) => ref.watch(goalRepositoryProvider).watchAll(),
);

final goalProvider = StreamProvider.family<GoalWithSaved?, String>(
  (ref, id) => ref.watch(goalRepositoryProvider).watchOne(id),
);

final goalContributionsProvider =
    StreamProvider.family<List<GoalContribution>, String>(
      (ref, id) => ref.watch(goalRepositoryProvider).watchContributions(id),
    );
