import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme_controller.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/utils/ids.dart';
import '../../dashboard/application/dashboard_providers.dart';
import '../../dashboard/domain/dashboard_calculations.dart';
import '../domain/budget_calculations.dart';

/// A budget with the window it currently covers and what has been spent in it.
class BudgetProgress {
  const BudgetProgress(this.plan, this.window, this.spent);
  final BudgetPlan plan;
  final DateWindow window;
  final int spent;
  BudgetPeriod get period => BudgetPeriod.parse(plan.period);
  int get remaining => plan.limitMinor - spent;
  double get ratio => spent / plan.limitMinor;
}

class BudgetRepository {
  BudgetRepository(this._db);
  final AppDatabase _db;

  /// Expenses in [w] for this budget's currency; split parts count towards
  /// their own categories. Transfers and income are never spending.
  Future<int> spentIn(BudgetPlan plan, DateWindow w) async {
    final vars = <Variable>[
      Variable.withString(plan.currencyCode),
      Variable.withDateTime(w.from),
      Variable.withDateTime(w.to),
    ];
    const range =
        "t.type = 'expense' AND t.currency_code = ? AND t.occurred_at BETWEEN ? AND ?";
    if (plan.categoryId == null) {
      final r = await _db
          .customSelect(
            'SELECT COALESCE(SUM(t.amount_minor),0) AS s FROM transactions t WHERE $range',
            variables: vars,
          )
          .getSingle();
      return r.read<int>('s');
    }
    // A budget on a parent category also counts its subcategories. Each
    // transaction (or split part) has one category, so nothing is doubled.
    String inScope(String col) =>
        '($col = ? OR $col IN (SELECT id FROM categories WHERE parent_id = ?))';
    final catVars = [
      ...vars,
      Variable.withString(plan.categoryId!),
      Variable.withString(plan.categoryId!),
    ];
    final direct = await _db
        .customSelect(
          'SELECT COALESCE(SUM(t.amount_minor),0) AS s FROM transactions t '
          'WHERE $range AND ${inScope('t.category_id')}',
          variables: catVars,
        )
        .getSingle();
    final split = await _db
        .customSelect(
          'SELECT COALESCE(SUM(s.amount_minor),0) AS s FROM transaction_splits s '
          'JOIN transactions t ON t.id = s.transaction_id '
          'WHERE $range AND ${inScope('s.category_id')}',
          variables: catVars,
        )
        .getSingle();
    return direct.read<int>('s') + split.read<int>('s');
  }

  DateWindow windowOf(BudgetPlan p, DateTime now, int weekStart) =>
      budgetWindow(
        BudgetPeriod.parse(p.period),
        now,
        start: p.startDate,
        end: p.endDate,
        weekStartDay: weekStart,
      );

  /// Live progress of all active budgets. Re-emits when budgets, transactions
  /// or splits change.
  Stream<List<BudgetProgress>> watchProgress({
    int weekStartDay = DateTime.monday,
  }) {
    return _db
        .customSelect(
          'SELECT 1',
          readsFrom: {_db.budgetPlans, _db.transactions, _db.transactionSplits},
        )
        .watch()
        .asyncMap((_) async {
          final plans =
              await (_db.select(_db.budgetPlans)
                    ..where((b) => b.isArchived.equals(false))
                    ..orderBy([(b) => OrderingTerm.asc(b.createdAt)]))
                  .get();
          final now = DateTime.now();
          return [
            for (final p in plans)
              () {
                final w = windowOf(p, now, weekStartDay);
                return (p, w);
              }(),
          ];
        })
        .asyncMap(
          (pairs) async => [
            for (final (p, w) in pairs)
              BudgetProgress(p, w, await spentIn(p, w)),
          ],
        );
  }

  /// Spend in the last [count] completed periods of a recurring budget.
  Future<List<({DateWindow window, int spent})>> history(
    BudgetPlan plan, {
    int count = 6,
    int weekStartDay = DateTime.monday,
  }) async {
    final period = BudgetPeriod.parse(plan.period);
    var w = windowOf(plan, DateTime.now(), weekStartDay);
    final out = <({DateWindow window, int spent})>[];
    for (var i = 0; i < count; i++) {
      final prev = previousBudgetWindow(period, w, weekStartDay: weekStartDay);
      if (prev == null) break;
      out.add((window: prev, spent: await spentIn(plan, prev)));
      w = prev;
    }
    return out;
  }

  Future<void> _validate({
    required String name,
    required int limitMinor,
    required BudgetPeriod period,
    String? categoryId,
    DateTime? start,
    DateTime? end,
  }) async {
    if (name.trim().isEmpty) {
      throw const FinanceException('Enter a budget name.');
    }
    if (limitMinor <= 0) {
      throw const FinanceException('The limit must be greater than zero.');
    }
    if (period == BudgetPeriod.custom) {
      if (start == null || end == null) {
        throw const FinanceException('Choose start and end dates.');
      }
      if (end.isBefore(start)) {
        throw const FinanceException(
          'The end date must not be before the start.',
        );
      }
    }
    if (categoryId != null) {
      final c = await (_db.select(
        _db.categories,
      )..where((c) => c.id.equals(categoryId))).getSingleOrNull();
      if (c == null || c.kind != 'expense') {
        throw const FinanceException('Choose an expense category.');
      }
    }
  }

  Future<String> create({
    required String name,
    required int limitMinor,
    required String currencyCode,
    required BudgetPeriod period,
    String? categoryId,
    DateTime? start,
    DateTime? end,
    bool alertsEnabled = true,
  }) async {
    await _validate(
      name: name,
      limitMinor: limitMinor,
      period: period,
      categoryId: categoryId,
      start: start,
      end: end,
    );
    final id = newId();
    final now = DateTime.now();
    await _db.transaction(() async {
      await _db
          .into(_db.budgetPlans)
          .insert(
            BudgetPlansCompanion.insert(
              id: id,
              name: name.trim(),
              categoryId: Value(categoryId),
              period: period.name,
              limitMinor: limitMinor,
              currencyCode: currencyCode,
              startDate: Value(period == BudgetPeriod.custom ? start : null),
              endDate: Value(period == BudgetPeriod.custom ? end : null),
              alertsEnabled: Value(alertsEnabled),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await _db.audit('budget', id, 'create');
    });
    return id;
  }

  Future<void> update(
    String id, {
    required String name,
    required int limitMinor,
    required BudgetPeriod period,
    String? categoryId,
    DateTime? start,
    DateTime? end,
    bool alertsEnabled = true,
  }) async {
    await _validate(
      name: name,
      limitMinor: limitMinor,
      period: period,
      categoryId: categoryId,
      start: start,
      end: end,
    );
    await _db.transaction(() async {
      await (_db.update(_db.budgetPlans)..where((b) => b.id.equals(id))).write(
        BudgetPlansCompanion(
          name: Value(name.trim()),
          categoryId: Value(categoryId),
          period: Value(period.name),
          limitMinor: Value(limitMinor),
          startDate: Value(period == BudgetPeriod.custom ? start : null),
          endDate: Value(period == BudgetPeriod.custom ? end : null),
          alertsEnabled: Value(alertsEnabled),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _db.audit('budget', id, 'update');
    });
  }

  Future<void> setArchived(String id, bool archived) async {
    await _db.transaction(() async {
      await (_db.update(_db.budgetPlans)..where((b) => b.id.equals(id))).write(
        BudgetPlansCompanion(
          isArchived: Value(archived),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _db.audit('budget', id, archived ? 'archive' : 'unarchive');
    });
  }

  Stream<BudgetPlan?> watchPlan(String id) => (_db.select(
    _db.budgetPlans,
  )..where((b) => b.id.equals(id))).watchSingleOrNull();
}

final budgetRepositoryProvider = Provider(
  (ref) => BudgetRepository(ref.watch(appDatabaseProvider)),
);

final budgetProgressProvider = StreamProvider<List<BudgetProgress>>(
  (ref) => ref
      .watch(budgetRepositoryProvider)
      .watchProgress(weekStartDay: ref.watch(weekStartProvider)),
);

final budgetPlanProvider = StreamProvider.family<BudgetPlan?, String>(
  (ref, id) => ref.watch(budgetRepositoryProvider).watchPlan(id),
);

final budgetHistoryProvider = FutureProvider.autoDispose
    .family<List<({DateWindow window, int spent})>, BudgetPlan>(
      (ref, plan) => ref
          .watch(budgetRepositoryProvider)
          .history(plan, weekStartDay: ref.watch(weekStartProvider)),
    );

/// User-configurable status thresholds, stored as whole percentages.
class BudgetThresholdsController extends Notifier<BudgetThresholds> {
  static const _kCaution = 'budget_caution_pct';
  static const _kCritical = 'budget_critical_pct';

  @override
  BudgetThresholds build() {
    final p = ref.watch(sharedPreferencesProvider);
    final t = BudgetThresholds(
      caution: (p.getInt(_kCaution) ?? 70) / 100,
      critical: (p.getInt(_kCritical) ?? 90) / 100,
    );
    return t.valid ? t : const BudgetThresholds();
  }

  Future<void> set(int cautionPct, int criticalPct) async {
    final t = BudgetThresholds(
      caution: cautionPct / 100,
      critical: criticalPct / 100,
    );
    if (!t.valid) {
      throw const FinanceException(
        'Caution must be below critical, and critical below 100%.',
      );
    }
    final p = ref.read(sharedPreferencesProvider);
    await p.setInt(_kCaution, cautionPct);
    await p.setInt(_kCritical, criticalPct);
    state = t;
  }
}

final budgetThresholdsProvider =
    NotifierProvider<BudgetThresholdsController, BudgetThresholds>(
      BudgetThresholdsController.new,
    );
