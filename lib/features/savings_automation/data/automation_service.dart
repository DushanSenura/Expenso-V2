import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/utils/ids.dart';
import '../../savings_goals/data/goal_repository.dart';
import '../domain/automation_rules.dart';

/// Internal savings automation. It only creates goal allocations (earmarks);
/// it never moves real money and never records income or spending.
/// Every firing is keyed by (rule, source) so it can happen at most once.
class SavingsAutomationService {
  SavingsAutomationService(this._db, this._goals);
  final AppDatabase _db;
  final GoalRepository _goals;

  RuleSpec _spec(SavingsRule r) => RuleSpec(
    type: r.type,
    valueMinor: r.valueMinor,
    percentBp: r.percentBp,
    incomeCategoryId: r.incomeCategoryId,
  );

  Future<String> addRule({
    required String goalId,
    required String type,
    int valueMinor = 0,
    int percentBp = 0,
    String? incomeCategoryId,
    bool requireApproval = true,
  }) async {
    final percentual =
        type == RuleType.percentIncome || type == RuleType.monthlySurplus;
    if (percentual && (percentBp <= 0 || percentBp > 10000)) {
      throw const FinanceException('Enter a percentage between 0 and 100.');
    }
    if (!percentual && valueMinor <= 0) {
      throw const FinanceException('Enter an amount greater than zero.');
    }
    if (!RuleType.labels.containsKey(type)) {
      throw const FinanceException('Unknown rule type.');
    }
    final id = newId();
    await _db.transaction(() async {
      await _db
          .into(_db.savingsRules)
          .insert(
            SavingsRulesCompanion.insert(
              id: id,
              goalId: goalId,
              type: type,
              valueMinor: Value(valueMinor),
              percentBp: Value(percentBp),
              incomeCategoryId: Value(incomeCategoryId),
              requireApproval: Value(requireApproval),
              createdAt: DateTime.now(),
            ),
          );
      await _db.audit('savings_rule', id, 'create', type);
    });
    return id;
  }

  Future<void> setEnabled(String ruleId, bool enabled) async {
    await (_db.update(_db.savingsRules)..where((r) => r.id.equals(ruleId)))
        .write(SavingsRulesCompanion(enabled: Value(enabled)));
    await _db.audit('savings_rule', ruleId, enabled ? 'enable' : 'disable');
  }

  /// Called after a transaction is created. Safe to call repeatedly.
  Future<void> processTransaction(String txId) async {
    final tx = await (_db.select(
      _db.transactions,
    )..where((t) => t.id.equals(txId))).getSingleOrNull();
    if (tx == null) return;
    final rules = await (_db.select(
      _db.savingsRules,
    )..where((r) => r.enabled.equals(true))).get();
    for (final r in rules) {
      if (tx.createdAt.isBefore(r.createdAt)) continue; // never retroactive
      await _fire(r, tx);
    }
  }

  Future<void> _fire(SavingsRule rule, Transaction tx) async {
    final goal = await (_db.select(
      _db.savingsGoals,
    )..where((g) => g.id.equals(rule.goalId))).getSingleOrNull();
    if (goal == null ||
        goal.isArchived ||
        goal.currencyCode != tx.currencyCode) {
      return;
    }
    final amount = allocationFor(
      _spec(rule),
      TxFacts(
        type: tx.type,
        amountMinor: tx.amountMinor,
        categoryId: tx.categoryId,
      ),
    );
    if (amount == null) return;
    await _record(rule, tx.id, amount);
  }

  /// Creates the allocation once; applies it immediately unless approval is
  /// required.
  Future<void> _record(SavingsRule rule, String sourceKey, int amount) async {
    String? toApply;
    await _db.transaction(() async {
      final exists =
          await (_db.select(_db.ruleAllocations)..where(
                (a) => a.ruleId.equals(rule.id) & a.sourceKey.equals(sourceKey),
              ))
              .getSingleOrNull();
      if (exists != null) return;
      final id = newId();
      await _db
          .into(_db.ruleAllocations)
          .insert(
            RuleAllocationsCompanion.insert(
              id: id,
              ruleId: rule.id,
              goalId: rule.goalId,
              sourceKey: sourceKey,
              amountMinor: amount,
              status: 'pending',
              createdAt: DateTime.now(),
            ),
          );
      if (!rule.requireApproval) toApply = id;
    });
    if (toApply != null) await approve(toApply!);
  }

  /// Handles anything missed while the app was closed: transactions entered
  /// since each rule was created, and finished months for surplus rules.
  Future<void> reconcile({DateTime? now}) async {
    now ??= DateTime.now();
    final rules = await (_db.select(
      _db.savingsRules,
    )..where((r) => r.enabled.equals(true))).get();
    for (final r in rules) {
      if (r.type == RuleType.monthlySurplus) {
        await _reconcileSurplus(r, now);
      } else {
        final txs = await (_db.select(
          _db.transactions,
        )..where((t) => t.createdAt.isBiggerOrEqualValue(r.createdAt))).get();
        for (final t in txs) {
          await _fire(r, t);
        }
      }
    }
  }

  Future<void> _reconcileSurplus(SavingsRule r, DateTime now) async {
    final goal = await (_db.select(
      _db.savingsGoals,
    )..where((g) => g.id.equals(r.goalId))).getSingleOrNull();
    if (goal == null || goal.isArchived) return;
    var m = DateTime(
      r.createdAt.year,
      r.createdAt.month + 1,
      1,
    ); // first full month
    final thisMonth = DateTime(now.year, now.month, 1);
    while (m.isBefore(thisMonth)) {
      final end = DateTime(
        m.year,
        m.month + 1,
        1,
      ).subtract(const Duration(milliseconds: 1));
      final row = await _db
          .customSelect(
            "SELECT COALESCE(SUM(CASE WHEN type='income' THEN amount_minor END),0) AS i, "
            "COALESCE(SUM(CASE WHEN type='expense' THEN amount_minor END),0) AS e "
            'FROM transactions WHERE currency_code = ? AND occurred_at BETWEEN ? AND ?',
            variables: [
              Variable.withString(goal.currencyCode),
              Variable.withDateTime(m),
              Variable.withDateTime(end),
            ],
          )
          .getSingle();
      final amount = surplusAllocation(
        _spec(r),
        row.read<int>('i'),
        row.read<int>('e'),
      );
      if (amount != null) await _record(r, surplusKey(m.year, m.month), amount);
      m = DateTime(m.year, m.month + 1, 1);
    }
  }

  Future<void> approve(String allocationId) async {
    await _db.transaction(() async {
      final a = await (_db.select(
        _db.ruleAllocations,
      )..where((x) => x.id.equals(allocationId))).getSingle();
      if (a.status != 'pending') return; // already handled: never apply twice
      try {
        final cid = await _goals.addEntry(
          a.goalId,
          a.amountMinor,
          source: 'automation',
          note: 'Automatic savings rule',
          enforceAccountLimit: false,
        );
        await (_db.update(
          _db.ruleAllocations,
        )..where((x) => x.id.equals(a.id))).write(
          RuleAllocationsCompanion(
            status: const Value('applied'),
            contributionId: Value(cid),
          ),
        );
      } on FinanceException {
        await (_db.update(_db.ruleAllocations)..where((x) => x.id.equals(a.id)))
            .write(const RuleAllocationsCompanion(status: Value('dismissed')));
      }
    });
  }

  Future<void> dismiss(String allocationId) async {
    await (_db.update(
          _db.ruleAllocations,
        )..where((x) => x.id.equals(allocationId) & x.status.equals('pending')))
        .write(const RuleAllocationsCompanion(status: Value('dismissed')));
  }

  Stream<List<SavingsRule>> watchRules() => (_db.select(
    _db.savingsRules,
  )..orderBy([(r) => OrderingTerm.desc(r.createdAt)])).watch();

  Stream<List<RuleAllocation>> watchAllocations() => (_db.select(
    _db.ruleAllocations,
  )..orderBy([(a) => OrderingTerm.desc(a.createdAt)])).watch();
}

final automationServiceProvider = Provider(
  (ref) => SavingsAutomationService(
    ref.watch(appDatabaseProvider),
    ref.watch(goalRepositoryProvider),
  ),
);

final savingsRulesProvider = StreamProvider<List<SavingsRule>>(
  (ref) => ref.watch(automationServiceProvider).watchRules(),
);

final ruleAllocationsProvider = StreamProvider<List<RuleAllocation>>(
  (ref) => ref.watch(automationServiceProvider).watchAllocations(),
);
