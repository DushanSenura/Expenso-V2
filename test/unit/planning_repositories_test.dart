import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/errors/finance_exception.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/budgets/data/budget_repository.dart';
import 'package:expenso_v2/features/budgets/domain/budget_calculations.dart';
import 'package:expenso_v2/features/dashboard/domain/dashboard_calculations.dart';
import 'package:expenso_v2/features/savings_automation/data/automation_service.dart';
import 'package:expenso_v2/features/savings_automation/domain/automation_rules.dart';
import 'package:expenso_v2/features/savings_goals/data/goal_repository.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late AccountRepository accounts;
  late TransactionRepository txs;
  late BudgetRepository budgets;
  late GoalRepository goals;
  late SavingsAutomationService auto;
  late String acct;
  late String food, fun, salary;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.seedDefaultCategories();
    accounts = AccountRepository(db);
    goals = GoalRepository(db, accounts);
    auto = SavingsAutomationService(db, goals);
    txs = TransactionRepository(db, onAdded: auto.processTransaction);
    budgets = BudgetRepository(db);
    final cats = await db.select(db.categories).get();
    food = cats.firstWhere((c) => c.name == 'Groceries').id;
    fun = cats.firstWhere((c) => c.name == 'Entertainment').id;
    salary = cats.firstWhere((c) => c.name == 'Salary').id;
    acct = await accounts.create(
      name: 'Main',
      type: 'bank',
      currency: Currency.lkr,
      openingBalanceMinor: 1000000,
    );
  });
  tearDown(() => db.close());

  Future<String> spend(
    int amt,
    String cat,
    DateTime at, {
    String code = 'LKR',
  }) => txs.add(
    TransactionInput(
      type: 'expense',
      amountMinor: amt,
      currencyCode: code,
      accountId: acct,
      categoryId: cat,
      occurredAt: at,
    ),
  );

  Future<String> earn(int amt, DateTime at, {String? cat}) => txs.add(
    TransactionInput(
      type: 'income',
      amountMinor: amt,
      currencyCode: 'LKR',
      accountId: acct,
      categoryId: cat ?? salary,
      occurredAt: at,
    ),
  );

  group('budgets', () {
    final mar = DateTime(2026, 3, 15);
    final win = monthWindow(mar);

    test(
      'spent counts category, split parts, and ignores income/transfers',
      () async {
        final foodBudget = await budgets.create(
          name: 'Food',
          limitMinor: 50000,
          currencyCode: 'LKR',
          period: BudgetPeriod.monthly,
          categoryId: food,
        );
        final overall = await budgets.create(
          name: 'All',
          limitMinor: 200000,
          currencyCode: 'LKR',
          period: BudgetPeriod.monthly,
        );
        await spend(10000, food, DateTime(2026, 3, 2));
        await spend(5000, fun, DateTime(2026, 3, 3));
        await spend(9999, food, DateTime(2026, 2, 28)); // other month
        await txs.add(
          TransactionInput(
            type: 'expense',
            amountMinor: 6000,
            currencyCode: 'LKR',
            accountId: acct,
            occurredAt: DateTime(2026, 3, 4),
            splits: [SplitInput(food, 2000), SplitInput(fun, 4000)],
          ),
        );
        await earn(99999, DateTime(2026, 3, 5));
        final other = await accounts.create(
          name: 'Other',
          type: 'cash',
          currency: Currency.lkr,
          openingBalanceMinor: 0,
        );
        await txs.add(
          TransactionInput(
            type: 'transfer',
            amountMinor: 7000,
            currencyCode: 'LKR',
            accountId: acct,
            toAccountId: other,
            occurredAt: DateTime(2026, 3, 6),
          ),
        );

        final plans = await db.select(db.budgetPlans).get();
        final f = plans.firstWhere((p) => p.id == foodBudget);
        final o = plans.firstWhere((p) => p.id == overall);
        expect(await budgets.spentIn(f, win), 12000); // 10000 + split 2000
        expect(await budgets.spentIn(o, win), 21000); // 10000+5000+6000
      },
    );

    test('validation', () async {
      expect(
        () => budgets.create(
          name: '',
          limitMinor: 1,
          currencyCode: 'LKR',
          period: BudgetPeriod.monthly,
        ),
        throwsA(isA<FinanceException>()),
      );
      expect(
        () => budgets.create(
          name: 'x',
          limitMinor: 0,
          currencyCode: 'LKR',
          period: BudgetPeriod.monthly,
        ),
        throwsA(isA<FinanceException>()),
      );
      expect(
        () => budgets.create(
          name: 'x',
          limitMinor: 10,
          currencyCode: 'LKR',
          period: BudgetPeriod.custom,
          start: DateTime(2026, 2, 1),
          end: DateTime(2026, 1, 1),
        ),
        throwsA(isA<FinanceException>()),
      );
      expect(
        () => budgets.create(
          name: 'x',
          limitMinor: 10,
          currencyCode: 'LKR',
          period: BudgetPeriod.monthly,
          categoryId: salary, // income category
        ),
        throwsA(isA<FinanceException>()),
      );
    });

    test('history lists previous periods', () async {
      final id = await budgets.create(
        name: 'Food',
        limitMinor: 50000,
        currencyCode: 'LKR',
        period: BudgetPeriod.monthly,
        categoryId: food,
      );
      final now = DateTime.now();
      final lastMonth = DateTime(now.year, now.month - 1, 10);
      await spend(4200, food, lastMonth);
      final plan = (await db.select(db.budgetPlans).get()).firstWhere(
        (p) => p.id == id,
      );
      final h = await budgets.history(plan, count: 3);
      expect(h.length, 3);
      expect(h.first.spent, 4200);
      expect(h[1].spent, 0);
    });

    test('progress stream reflects new spending', () async {
      await budgets.create(
        name: 'Overall',
        limitMinor: 10000,
        currencyCode: 'LKR',
        period: BudgetPeriod.monthly,
      );
      final now = DateTime.now();
      await spend(2500, food, DateTime(now.year, now.month, now.day));
      final p = (await budgets.watchProgress().first).single;
      expect(p.spent, 2500);
      expect(p.remaining, 7500);
    });
  });

  group('goals', () {
    Future<String> goal({String? account, int target = 100000}) => goals.create(
      name: 'Laptop',
      targetMinor: target,
      currencyCode: 'LKR',
      accountId: account,
    );

    test('contribute and withdraw leave account balances unchanged', () async {
      final g = await goal(account: acct);
      await goals.addEntry(g, 30000);
      await goals.addEntry(g, -10000);
      expect((await goals.watchOne(g).first)!.savedMinor, 20000);
      final bal = (await accounts.watchAll().first).single.balanceMinor;
      expect(bal, 1000000);
      expect(await goals.unallocated(acct), 980000);
    });

    test('cannot over-withdraw or over-allocate an account', () async {
      final g = await goal(account: acct);
      expect(() => goals.addEntry(g, -1), throwsA(isA<FinanceException>()));
      await goals.addEntry(g, 900000);
      final g2 = await goal(account: acct);
      expect(
        () => goals.addEntry(g2, 200000),
        throwsA(isA<FinanceException>()),
      );
      await goals.addEntry(g2, 100000); // exactly what is left
      expect(await goals.unallocated(acct), 0);
    });

    test(
      'funding account must match goal currency; archived goals reject entries',
      () async {
        final usd = await accounts.create(
          name: 'USD',
          type: 'bank',
          currency: Currency.usd,
          openingBalanceMinor: 0,
        );
        expect(() => goal(account: usd), throwsA(isA<FinanceException>()));
        final g = await goal();
        await goals.setArchived(g, true);
        expect(() => goals.addEntry(g, 100), throwsA(isA<FinanceException>()));
      },
    );

    test('completed flag and ratio', () async {
      final g = await goal(target: 1000);
      await goals.addEntry(g, 1000);
      final w = (await goals.watchOne(g).first)!;
      expect(w.completed, isTrue);
      expect(w.ratio, 1.0);
    });
  });

  group('automation', () {
    Future<String> goalFor() =>
        goals.create(name: 'Fund', targetMinor: 10000000, currencyCode: 'LKR');
    Future<int> saved(String g) async =>
        (await goals.watchOne(g).first)!.savedMinor;

    test(
      'percent rule applies once, immediately when approval is off',
      () async {
        final g = await goalFor();
        await auto.addRule(
          goalId: g,
          type: RuleType.percentIncome,
          percentBp: 1000,
          requireApproval: false,
        );
        final id = await earn(300000, DateTime.now());
        expect(await saved(g), 30000);
        // Reprocessing and reconciling never double-allocates.
        await auto.processTransaction(id);
        await auto.reconcile();
        await auto.reconcile();
        expect(await saved(g), 30000);
        expect((await db.select(db.ruleAllocations).get()).length, 1);
      },
    );

    test(
      'approval flow: pending until approved; approving twice is safe',
      () async {
        final g = await goalFor();
        await auto.addRule(
          goalId: g,
          type: RuleType.fixedOnIncome,
          valueMinor: 50000,
        );
        await earn(100000, DateTime.now());
        expect(await saved(g), 0);
        final a = (await db.select(db.ruleAllocations).get()).single;
        expect(a.status, 'pending');
        await auto.approve(a.id);
        await auto.approve(a.id);
        expect(await saved(g), 50000);
        expect(
          (await db.select(db.ruleAllocations).get()).single.status,
          'applied',
        );
      },
    );

    test('dismissed allocations are never applied or recreated', () async {
      final g = await goalFor();
      await auto.addRule(
        goalId: g,
        type: RuleType.fixedOnIncome,
        valueMinor: 50000,
      );
      await earn(100000, DateTime.now());
      final a = (await db.select(db.ruleAllocations).get()).single;
      await auto.dismiss(a.id);
      await auto.approve(a.id);
      await auto.reconcile();
      expect(await saved(g), 0);
      expect((await db.select(db.ruleAllocations).get()).length, 1);
    });

    test('rules are not retroactive and do not fire when disabled', () async {
      final g = await goalFor();
      await earn(100000, DateTime.now()); // before the rule exists
      // Timestamps are stored with one-second precision.
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      final r = await auto.addRule(
        goalId: g,
        type: RuleType.percentIncome,
        percentBp: 1000,
        requireApproval: false,
      );
      await auto.reconcile();
      expect(await saved(g), 0);
      await auto.setEnabled(r, false);
      await earn(100000, DateTime.now());
      expect(await saved(g), 0);
    });

    test(
      'round-up rule uses expenses only and keeps ledger untouched',
      () async {
        final g = await goalFor();
        await auto.addRule(
          goalId: g,
          type: RuleType.roundUp,
          valueMinor: 10000,
          requireApproval: false,
        );
        await spend(123456, food, DateTime.now());
        expect(await saved(g), 6544);
        // Account lost only the purchase, not the round-up.
        expect(
          (await accounts.watchAll().first).single.balanceMinor,
          1000000 - 123456,
        );
      },
    );

    test('monthly surplus fires once per finished month', () async {
      final g = await goalFor();
      final rule = await auto.addRule(
        goalId: g,
        type: RuleType.monthlySurplus,
        percentBp: 5000,
        requireApproval: false,
      );
      // Pretend the rule was created in January; data exists for February.
      await (db.update(db.savingsRules)..where((r) => r.id.equals(rule))).write(
        SavingsRulesCompanion(createdAt: Value(DateTime(2026, 1, 10))),
      );
      await earn(100000, DateTime(2026, 2, 5));
      await spend(40000, food, DateTime(2026, 2, 6));
      await auto.reconcile(now: DateTime(2026, 3, 3));
      await auto.reconcile(now: DateTime(2026, 3, 20));
      expect(await saved(g), 30000); // 50% of 60000
      final keys = (await db.select(db.ruleAllocations).get()).map(
        (a) => a.sourceKey,
      );
      expect(keys, contains('surplus:2026-02'));
    });

    test('rule validation', () async {
      final g = await goalFor();
      expect(
        () =>
            auto.addRule(goalId: g, type: RuleType.percentIncome, percentBp: 0),
        throwsA(isA<FinanceException>()),
      );
      expect(
        () => auto.addRule(goalId: g, type: RuleType.roundUp, valueMinor: 0),
        throwsA(isA<FinanceException>()),
      );
    });
  });
}
