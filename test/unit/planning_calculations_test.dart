import 'package:expenso_v2/features/budgets/domain/budget_calculations.dart';
import 'package:expenso_v2/features/dashboard/domain/dashboard_calculations.dart';
import 'package:expenso_v2/features/savings_automation/domain/automation_rules.dart';
import 'package:expenso_v2/features/savings_goals/domain/goal_calculations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('budget status', () {
    const t = BudgetThresholds();
    test('default thresholds', () {
      expect(statusFor(0, 1000, t), BudgetStatus.healthy);
      expect(statusFor(699, 1000, t), BudgetStatus.healthy);
      expect(statusFor(700, 1000, t), BudgetStatus.caution);
      expect(statusFor(899, 1000, t), BudgetStatus.caution);
      expect(statusFor(900, 1000, t), BudgetStatus.critical);
      expect(statusFor(999, 1000, t), BudgetStatus.critical);
      expect(statusFor(1000, 1000, t), BudgetStatus.exceeded);
      expect(statusFor(5000, 1000, t), BudgetStatus.exceeded);
    });
    test('custom thresholds', () {
      const c = BudgetThresholds(caution: 0.5, critical: 0.8);
      expect(statusFor(500, 1000, c), BudgetStatus.caution);
      expect(statusFor(800, 1000, c), BudgetStatus.critical);
      expect(
        const BudgetThresholds(caution: 0.9, critical: 0.8).valid,
        isFalse,
      );
    });
  });

  group('budget windows', () {
    final now = DateTime(2026, 3, 18, 15); // Wednesday
    test('daily / weekly / monthly / custom', () {
      expect(budgetWindow(BudgetPeriod.daily, now).from, DateTime(2026, 3, 18));
      final w = budgetWindow(BudgetPeriod.weekly, now);
      expect(w.from, DateTime(2026, 3, 16));
      expect(w.to.day, 22);
      final sun = budgetWindow(
        BudgetPeriod.weekly,
        now,
        weekStartDay: DateTime.sunday,
      );
      expect(sun.from, DateTime(2026, 3, 15));
      final m = budgetWindow(BudgetPeriod.monthly, now);
      expect(m.from, DateTime(2026, 3, 1));
      expect(m.to.day, 31);
      final c = budgetWindow(
        BudgetPeriod.custom,
        now,
        start: DateTime(2026, 1, 10),
        end: DateTime(2026, 2, 5),
      );
      expect(c.from, DateTime(2026, 1, 10));
      expect(c.to.month, 2);
    });
    test('previous window', () {
      final cur = budgetWindow(BudgetPeriod.monthly, now);
      expect(
        previousBudgetWindow(BudgetPeriod.monthly, cur)!.from,
        DateTime(2026, 2, 1),
      );
      final jan = budgetWindow(BudgetPeriod.monthly, DateTime(2026, 1, 5));
      expect(
        previousBudgetWindow(BudgetPeriod.monthly, jan)!.from,
        DateTime(2025, 12, 1),
      );
      expect(previousBudgetWindow(BudgetPeriod.custom, cur), isNull);
    });
  });

  group('forecast', () {
    final w = monthWindow(DateTime(2026, 3, 1)); // 31 days
    test('linear run rate and exceed flag', () {
      final f = forecastFor(
        period: BudgetPeriod.monthly,
        spent: 10000,
        limit: 25000,
        window: w,
        now: DateTime(2026, 3, 10), // 10 days elapsed
      )!;
      expect(f.projectedMinor, 31000);
      expect(f.willExceed, isTrue);
    });
    test('null when meaningless', () {
      int? f(BudgetPeriod p, DateTime now) => forecastFor(
        period: p,
        spent: 100,
        limit: 1000,
        window: w,
        now: now,
      )?.projectedMinor;
      expect(f(BudgetPeriod.daily, DateTime(2026, 3, 10)), isNull);
      expect(f(BudgetPeriod.monthly, DateTime(2026, 3, 1)), isNull); // 1 day
      expect(f(BudgetPeriod.monthly, DateTime(2026, 4, 2)), isNull); // over
    });
    test('daily allowance', () {
      expect(
        dailyAllowance(
          spent: 10000,
          limit: 31000,
          window: w,
          now: DateTime(2026, 3, 11),
        ),
        1000, // 21000 left over 21 days
      );
      expect(
        dailyAllowance(
          spent: 40000,
          limit: 31000,
          window: w,
          now: DateTime(2026, 3, 11),
        ),
        0,
      );
    });
  });

  group('goals', () {
    final now = DateTime(2026, 6, 1);
    test('required monthly rounds up', () {
      expect(
        requiredMonthly(
          target: 100000,
          saved: 10000,
          deadline: DateTime(2026, 12, 1),
          now: now,
        ),
        15000, // 90000 / 6 months
      );
      expect(
        requiredMonthly(
          target: 1000,
          saved: 0,
          deadline: DateTime(2026, 8, 1),
          now: now,
        ),
        500,
      );
      expect(
        requiredMonthly(
          target: 1000,
          saved: 1000,
          deadline: DateTime(2026, 8, 1),
          now: now,
        ),
        isNull,
      );
      expect(
        requiredMonthly(target: 1000, saved: 0, deadline: null, now: now),
        isNull,
      );
      // deadline passed: everything remaining is due now
      expect(
        requiredMonthly(
          target: 1000,
          saved: 400,
          deadline: DateTime(2026, 5, 1),
          now: now,
        ),
        600,
      );
    });
    test('average pace and completion estimate', () {
      final entries = [
        GoalEntry(30000, DateTime(2026, 4, 2)),
        GoalEntry(30000, DateTime(2026, 5, 2)),
        GoalEntry(30000, DateTime(2026, 5, 30)),
      ];
      final pace = averageMonthly(entries, now);
      expect(pace, inInclusiveRange(45000, 46000)); // 90000 over ~2 months
      final done = estimatedCompletion(
        target: 180000,
        saved: 90000,
        monthlyPace: 30000,
        now: now,
      )!;
      expect(done.difference(now).inDays, inInclusiveRange(88, 94));
      expect(
        estimatedCompletion(target: 100, saved: 100, monthlyPace: 10, now: now),
        isNull,
      );
      expect(
        estimatedCompletion(target: 100, saved: 0, monthlyPace: 0, now: now),
        isNull,
      );
      expect(averageMonthly(const [], now), 0);
    });
    test('milestones', () {
      final m = milestones(1000, 520);
      expect(m.map((e) => e.reached).toList(), [true, true, false, false]);
      expect(milestones(1000, 1000).every((e) => e.reached), isTrue);
    });
    test('recommendation text', () {
      String r(int saved, int pace, DateTime? dl) => recommendationFor(
        target: 100000,
        saved: saved,
        deadline: dl,
        monthlyPace: pace,
        now: now,
        fmt: (m) => '$m',
      );
      expect(r(100000, 0, null), contains('reached'));
      expect(r(0, 0, null), contains('first contribution'));
      expect(r(0, 5000, DateTime(2026, 12, 1)), contains('Aim for'));
      expect(r(0, 99999, DateTime(2026, 12, 1)), contains('On track'));
    });
  });

  group('automation rules', () {
    test('percent of income, optional category', () {
      const rule = RuleSpec(
        type: RuleType.percentIncome,
        percentBp: 1000,
        incomeCategoryId: 'salary',
      );
      expect(
        allocationFor(
          rule,
          const TxFacts(
            type: 'income',
            amountMinor: 250000,
            categoryId: 'salary',
          ),
        ),
        25000,
      );
      expect(
        allocationFor(
          rule,
          const TxFacts(
            type: 'income',
            amountMinor: 250000,
            categoryId: 'gift',
          ),
        ),
        isNull,
      );
      expect(
        allocationFor(
          rule,
          const TxFacts(type: 'expense', amountMinor: 250000),
        ),
        isNull,
      );
      const any = RuleSpec(type: RuleType.percentIncome, percentBp: 333);
      expect(
        allocationFor(any, const TxFacts(type: 'income', amountMinor: 1000)),
        33,
      ); // rounds
    });
    test('fixed amount after income', () {
      const rule = RuleSpec(type: RuleType.fixedOnIncome, valueMinor: 500000);
      expect(
        allocationFor(rule, const TxFacts(type: 'income', amountMinor: 1)),
        500000,
      );
    });
    test('round up', () {
      const rule = RuleSpec(
        type: RuleType.roundUp,
        valueMinor: 10000,
      ); // to nearest 100.00
      expect(
        allocationFor(
          rule,
          const TxFacts(type: 'expense', amountMinor: 123456),
        ),
        6544,
      );
      expect(
        allocationFor(
          rule,
          const TxFacts(type: 'expense', amountMinor: 120000),
        ),
        isNull,
      );
      expect(
        allocationFor(rule, const TxFacts(type: 'income', amountMinor: 123456)),
        isNull,
      );
    });
    test('monthly surplus', () {
      const rule = RuleSpec(type: RuleType.monthlySurplus, percentBp: 5000);
      expect(surplusAllocation(rule, 100000, 60000), 20000);
      expect(surplusAllocation(rule, 50000, 60000), isNull);
      expect(surplusKey(2026, 3), 'surplus:2026-03');
    });
  });
}
