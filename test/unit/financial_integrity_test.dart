import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/analytics/domain/analytics_calculations.dart';
import 'package:expenso_v2/features/bills/data/bill_repository.dart';
import 'package:expenso_v2/features/budgets/domain/budget_calculations.dart';
import 'package:expenso_v2/features/dashboard/domain/dashboard_calculations.dart';
import 'package:expenso_v2/features/fixed_deposits/domain/fd_calculator.dart';
import 'package:expenso_v2/features/recurring_transactions/domain/recurrence.dart';
import 'package:expenso_v2/features/savings_automation/data/automation_service.dart';
import 'package:expenso_v2/features/savings_automation/domain/automation_rules.dart';
import 'package:expenso_v2/features/savings_goals/data/goal_repository.dart';
import 'package:expenso_v2/features/subscriptions/data/subscription_repository.dart';
import 'package:expenso_v2/features/bills/data/payment_recorder.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late AccountRepository accounts;
  late TransactionRepository txs;
  late BillRepository bills;
  late SubscriptionRepository subs;
  late GoalRepository goals;
  late SavingsAutomationService auto;
  late String acct, cat, salary;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.seedDefaultCategories();
    accounts = AccountRepository(db);
    goals = GoalRepository(db, accounts);
    auto = SavingsAutomationService(db, goals);
    txs = TransactionRepository(db, onAdded: auto.processTransaction);
    final recorder = PaymentRecorder(db, txs);
    bills = BillRepository(db, recorder);
    subs = SubscriptionRepository(db, recorder);
    final cats = await db.select(db.categories).get();
    cat = cats.firstWhere((c) => c.name == 'Bills & Utilities').id;
    salary = cats.firstWhere((c) => c.name == 'Salary').id;
    acct = await accounts.create(
      name: 'Main',
      type: 'bank',
      currency: Currency.lkr,
      openingBalanceMinor: 10000000,
    );
  });
  tearDown(() => db.close());

  Future<int> balance() async =>
      (await accounts.watchAll().first).single.balanceMinor;

  Future<Bill> bill(String id) =>
      (db.select(db.bills)..where((b) => b.id.equals(id))).getSingle();

  Future<String> txOf(String billId) async => (await (db.select(
    db.obligationPayments,
  )..where((p) => p.obligationId.equals(billId))).getSingle()).transactionId!;

  group('bill due dates when a payment is deleted', () {
    test('a recurring bill becomes due again; undo moves it forward', () async {
      final id = await bills.create(
        name: 'Electricity',
        amountMinor: 450000,
        currencyCode: 'LKR',
        dueDate: DateTime(2026, 3, 10),
        recurrence: Frequency.monthly,
        accountId: acct,
        categoryId: cat,
      );
      await bills.markPaid(id);
      expect((await bill(id)).nextDue, DateTime(2026, 4, 10));
      expect(await balance(), 10000000 - 450000);

      final snap = await txs.delete(await txOf(id));
      expect((await bill(id)).nextDue, DateTime(2026, 3, 10));
      expect(await balance(), 10000000);
      expect(await db.select(db.obligationPayments).get(), isEmpty);

      await txs.restore(snap);
      expect((await bill(id)).nextDue, DateTime(2026, 4, 10));
      expect(await balance(), 10000000 - 450000);
      expect(await db.select(db.obligationPayments).get(), hasLength(1));
    });

    test('a paid one-off bill is unpaid again', () async {
      final id = await bills.create(
        name: 'Fine',
        amountMinor: 1000,
        currencyCode: 'LKR',
        dueDate: DateTime(2026, 3, 10),
        accountId: acct,
        categoryId: cat,
      );
      await bills.markPaid(id);
      expect((await bill(id)).nextDue, isNull);
      final snap = await txs.delete(await txOf(id));
      expect((await bill(id)).nextDue, DateTime(2026, 3, 10));
      await txs.restore(snap);
      expect((await bill(id)).nextDue, isNull);
    });

    test('an older payment is not rewound past later payments', () async {
      final id = await bills.create(
        name: 'Rent',
        amountMinor: 1000,
        currencyCode: 'LKR',
        dueDate: DateTime(2026, 1, 5),
        recurrence: Frequency.monthly,
        accountId: acct,
        categoryId: cat,
      );
      await bills.markPaid(id); // Jan
      await bills.markPaid(id); // Feb
      final jan = await (db.select(
        db.obligationPayments,
      )..where((p) => p.dueDate.equals(DateTime(2026, 1, 5)))).getSingle();
      await txs.delete(jan.transactionId!);
      // Feb stays paid, so March remains the next unpaid date.
      expect((await bill(id)).nextDue, DateTime(2026, 3, 5));
    });

    test('a subscription renewal is rewound and restored', () async {
      final id = await subs.create(
        name: 'Streaming',
        amountMinor: 99000,
        currencyCode: 'LKR',
        cycle: Frequency.monthly,
        nextRenewal: DateTime(2026, 3, 31),
        accountId: acct,
        categoryId: cat,
      );
      await subs.recordRenewal(id);
      Future<DateTime> renewal() async => (await (db.select(
        db.subscriptions,
      )..where((s) => s.id.equals(id))).getSingle()).nextRenewal;
      expect(await renewal(), DateTime(2026, 4, 30));
      final snap = await txs.delete(await txOf(id));
      expect(await renewal(), DateTime(2026, 3, 31));
      await txs.restore(snap);
      expect(await renewal(), DateTime(2026, 4, 30));
    });
  });

  group('savings allocations when the income is deleted', () {
    Future<String> earn(int minor) => txs.add(
      TransactionInput(
        type: 'income',
        amountMinor: minor,
        currencyCode: 'LKR',
        accountId: acct,
        categoryId: salary,
        occurredAt: DateTime.now(),
      ),
    );

    test('a pending suggestion disappears and returns on undo', () async {
      final g = await goals.create(
        name: 'Fund',
        targetMinor: 10000000,
        currencyCode: 'LKR',
      );
      await auto.addRule(
        goalId: g,
        type: RuleType.percentIncome,
        percentBp: 1000,
      );
      final id = await earn(300000);
      expect(await db.select(db.ruleAllocations).get(), hasLength(1));
      final snap = await txs.delete(id);
      expect(await db.select(db.ruleAllocations).get(), isEmpty);
      await txs.restore(snap);
      final back = await db.select(db.ruleAllocations).get();
      expect(back.single.status, 'pending');
      expect(back.single.amountMinor, 30000);
    });

    test('an applied allocation is kept (money was earmarked)', () async {
      final g = await goals.create(
        name: 'Fund',
        targetMinor: 10000000,
        currencyCode: 'LKR',
      );
      await auto.addRule(
        goalId: g,
        type: RuleType.percentIncome,
        percentBp: 1000,
        requireApproval: false,
      );
      final id = await earn(300000);
      await txs.delete(id);
      final rows = await db.select(db.ruleAllocations).get();
      expect(rows.single.status, 'applied');
      expect((await goals.watchOne(g).first)!.savedMinor, 30000);
    });
  });

  group('analytics stay single-currency', () {
    test('merchant totals never add different currencies', () {
      Transaction t(String id, String cur, int amt) => Transaction(
        id: id,
        type: 'expense',
        amountMinor: amt,
        currencyCode: cur,
        accountId: 'a',
        merchant: 'Uber',
        occurredAt: DateTime(2026, 3, 1),
        createdAt: DateTime(2026, 3, 1),
        updatedAt: DateTime(2026, 3, 1),
      );
      final all = [t('1', 'LKR', 500), t('2', 'USD', 900), t('3', 'LKR', 200)];
      expect(merchantTotals(all, currencyCode: 'LKR').single.total, 700);
      expect(merchantTotals(all, currencyCode: 'USD').single.total, 900);
    });
  });

  group('date boundaries', () {
    test('month windows at year end and in a leap February', () {
      final dec = monthWindow(DateTime(2026, 12, 31, 23, 59));
      expect(dec.from, DateTime(2026, 12, 1));
      expect(dec.to, DateTime(2026, 12, 31, 23, 59, 59, 999));
      final feb = monthWindow(DateTime(2028, 2, 10));
      expect(feb.to.day, 29);
      expect(monthWindow(DateTime(2027, 2, 10)).to.day, 28);
    });

    test('a week that spans New Year', () {
      final w = budgetWindow(
        BudgetPeriod.weekly,
        DateTime(2025, 12, 31),
        weekStartDay: DateTime.monday,
      );
      expect(w.from, DateTime(2025, 12, 29));
      expect(w.to.year, 2026);
      expect(w.to.day, 4);
    });

    test('previous monthly window across January', () {
      final cur = budgetWindow(BudgetPeriod.monthly, DateTime(2026, 1, 15));
      final prev = previousBudgetWindow(BudgetPeriod.monthly, cur)!;
      expect(prev.from, DateTime(2025, 12, 1));
    });

    test('anchored monthly dates survive short months and leap years', () {
      var d = DateTime(2027, 12, 31);
      final seen = <DateTime>[];
      for (var i = 0; i < 3; i++) {
        d = nextOccurrence(d, Frequency.monthly, anchorDay: 31);
        seen.add(d);
      }
      expect(seen, [
        DateTime(2028, 1, 31),
        DateTime(2028, 2, 29), // leap year
        DateTime(2028, 3, 31),
      ]);
      expect(
        nextOccurrence(DateTime(2028, 2, 29), Frequency.yearly, anchorDay: 29),
        DateTime(2029, 2, 28),
      );
    });

    test('a transaction at 23:59:59 belongs to its own month', () async {
      final cats = await db.select(db.categories).get();
      final food = cats.firstWhere((c) => c.name == 'Groceries').id;
      for (final at in [
        DateTime(2026, 1, 31, 23, 59, 59),
        DateTime(2026, 2, 1, 0, 0, 0),
      ]) {
        await txs.add(
          TransactionInput(
            type: 'expense',
            amountMinor: 100,
            currencyCode: 'LKR',
            accountId: acct,
            categoryId: food,
            occurredAt: at,
          ),
        );
      }
      final jan = monthWindow(DateTime(2026, 1, 15));
      final feb = monthWindow(DateTime(2026, 2, 15));
      Future<int> count(DateWindow w) async => (await txs.fetchAll(
        TransactionFilter(from: w.from, to: w.to),
      )).length;
      expect(await count(jan), 1);
      expect(await count(feb), 1);
    });

    test('fixed deposit interest across a leap day uses real day counts', () {
      final q = quoteFor(
        principalMinor: 10000000,
        rateBp: 1000,
        start: DateTime(2028, 1, 1),
        end: DateTime(2029, 1, 1), // 366 days
        method: InterestMethod.simple,
      );
      expect(q.days, 366);
      expect(q.interest, (10000000 * 0.10 * 366 / 365).round());
      expect(q.maturity, q.principal + q.interest);
      final none = quoteFor(
        principalMinor: 10000000,
        rateBp: 1000,
        start: DateTime(2028, 3, 1),
        end: DateTime(2028, 3, 1),
        method: InterestMethod.compound,
      );
      expect(none.interest, 0);
    });
  });
}
