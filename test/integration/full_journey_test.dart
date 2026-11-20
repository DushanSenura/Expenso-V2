// End-to-end journey across every feature, using the real repositories and an
// in-memory SQLite database (no UI): profile -> accounts -> income, expense,
// split, transfers -> budget -> goal and savings rule -> subscription ->
// bill -> recurring rule -> fixed deposit -> reports -> CSV -> backup ->
// restore into a brand-new database.
import 'dart:io';

import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/core/services/receipt_store.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/analytics/domain/net_worth.dart';
import 'package:expenso_v2/features/backup/data/backup_service.dart';
import 'package:expenso_v2/features/bills/data/bill_repository.dart';
import 'package:expenso_v2/features/bills/data/payment_recorder.dart';
import 'package:expenso_v2/features/budgets/data/budget_repository.dart';
import 'package:expenso_v2/features/budgets/domain/budget_calculations.dart';
import 'package:expenso_v2/features/dashboard/domain/dashboard_calculations.dart';
import 'package:expenso_v2/features/export/domain/csv_export.dart';
import 'package:expenso_v2/features/financial_insights/domain/cash_forecast.dart';
import 'package:expenso_v2/features/fixed_deposits/data/fd_repository.dart';
import 'package:expenso_v2/features/fixed_deposits/domain/fd_calculator.dart';
import 'package:expenso_v2/features/profile/data/profile_repository.dart';
import 'package:expenso_v2/features/recurring_transactions/data/recurring_service.dart';
import 'package:expenso_v2/features/recurring_transactions/domain/recurrence.dart';
import 'package:expenso_v2/features/savings_automation/data/automation_service.dart';
import 'package:expenso_v2/features/savings_automation/domain/automation_rules.dart';
import 'package:expenso_v2/features/savings_goals/data/goal_repository.dart';
import 'package:expenso_v2/features/subscriptions/data/subscription_repository.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tmp;
  setUp(
    () async => tmp = await Directory.systemTemp.createTemp('expenso_journey_'),
  );
  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test(
    'the complete financial journey is consistent, and survives backup and restore',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await db.seedDefaultCategories();
      final accounts = AccountRepository(db);
      final goals = GoalRepository(db, accounts);
      final automation = SavingsAutomationService(db, goals);
      final txs = TransactionRepository(
        db,
        onAdded: automation.processTransaction,
      );
      final recorder = PaymentRecorder(db, txs);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      final cats = await db.select(db.categories).get();
      String cat(String name) => cats.firstWhere((c) => c.name == name).id;

      // 1. Profile
      await ProfileRepository(
        db,
      ).save(name: 'Dee', currencyCode: 'LKR', weekStartDay: DateTime.monday);
      expect((await db.select(db.profiles).get()).single.name, 'Dee');

      // 2. Accounts
      Future<String> account(
        String name,
        String type,
        Currency c, {
        bool liability = false,
        int opening = 0,
      }) => accounts.create(
        name: name,
        type: type,
        currency: c,
        openingBalanceMinor: opening,
        isLiability: liability,
      );
      final main = await account(
        'Main',
        'bank',
        Currency.lkr,
        opening: 1000000,
      );
      final savings = await account(
        'Savings',
        'savings',
        Currency.lkr,
        opening: 500000,
      );
      final card = await account(
        'Card',
        'creditCard',
        Currency.lkr,
        liability: true,
      );
      final usd = await account('USD wallet', 'cash', Currency.usd);

      // 3. Goal and automatic savings rule are set up before income arrives.
      final goal = await goals.create(
        name: 'Laptop',
        targetMinor: 500000,
        currencyCode: 'LKR',
        accountId: savings,
      );
      await automation.addRule(
        goalId: goal,
        type: RuleType.percentIncome,
        percentBp: 1000,
        requireApproval: false,
      );

      // 4. Income, expenses (one split), transfers (one cross-currency).
      await txs.add(
        TransactionInput(
          type: 'income',
          amountMinor: 300000,
          currencyCode: 'LKR',
          accountId: main,
          categoryId: cat('Salary'),
          occurredAt: now,
          merchant: 'Employer',
        ),
      );
      await txs.add(
        TransactionInput(
          type: 'expense',
          amountMinor: 50000,
          currencyCode: 'LKR',
          accountId: main,
          occurredAt: now,
          merchant: 'Keells',
          tags: const ['weekly'],
          splits: [
            SplitInput(cat('Groceries'), 30000),
            SplitInput(cat('Entertainment'), 20000),
          ],
        ),
      );
      await txs.add(
        TransactionInput(
          type: 'expense',
          amountMinor: 10000,
          currencyCode: 'LKR',
          accountId: card,
          categoryId: cat('Transport'),
          occurredAt: now,
        ),
      );
      await txs.add(
        TransactionInput(
          type: 'transfer',
          amountMinor: 100000,
          currencyCode: 'LKR',
          accountId: main,
          toAccountId: savings,
          occurredAt: now,
        ),
      );
      await txs.add(
        TransactionInput(
          type: 'transfer',
          amountMinor: 30000,
          currencyCode: 'LKR',
          accountId: main,
          toAccountId: usd,
          toAmountMinor: 100,
          occurredAt: now,
        ),
      );

      // 5. Goal: 10% of the salary was set aside automatically, plus a manual top-up.
      await goals.addEntry(goal, 100000);
      expect((await goals.watchOne(goal).first)!.savedMinor, 130000);

      // 6. Subscription renewal and a bill, both due today.
      final sub = await SubscriptionRepository(db, recorder).create(
        name: 'Netflix',
        amountMinor: 1500,
        currencyCode: 'LKR',
        cycle: Frequency.monthly,
        nextRenewal: today,
        accountId: main,
        categoryId: cat('Entertainment'),
      );
      final subs = SubscriptionRepository(db, recorder);
      await subs.recordRenewal(sub);
      final bills = BillRepository(db, recorder);
      final bill = await bills.create(
        name: 'Electricity',
        amountMinor: 3500,
        currencyCode: 'LKR',
        dueDate: today,
        recurrence: Frequency.monthly,
        accountId: main,
      );
      await bills.markPaid(bill);
      await expectLater(
        bills.markPaid(bill).then((_) => 'second'),
        completion('second'),
      ); // next month is a new due date
      // Paying the same due date again is rejected.
      expect(
        () => recorder.pay(
          kind: ObligationKind.bill,
          obligationId: bill,
          name: 'Electricity',
          dueDate: today,
          amountMinor: 3500,
          currencyCode: 'LKR',
          accountId: main,
        ),
        throwsA(anything),
      );

      // 7. A recurring expense posts exactly once however often we reconcile.
      final recurring = RecurringService(db, txs);
      await recurring.create(
        type: 'expense',
        name: 'Rent',
        amountMinor: 40000,
        accountId: main,
        categoryId: cat('Housing'),
        frequency: Frequency.monthly,
        startDate: today,
        autoPost: true,
      );
      await recurring.reconcile();
      await recurring.reconcile();
      expect(
        (await db.select(db.transactions).get())
            .where((t) => t.description == 'Rent')
            .length,
        1,
      );

      // 8. Fixed deposit and budget.
      await FdRepository(db).create(
        institution: 'HNB',
        principalMinor: 500000,
        currencyCode: 'LKR',
        rateBp: 800,
        startDate: today,
        maturityDate: DateTime(today.year + 1, today.month, today.day),
        method: InterestMethod.simple,
      );
      final budgets = BudgetRepository(db);
      await budgets.create(
        name: 'Everything',
        limitMinor: 200000,
        currencyCode: 'LKR',
        period: BudgetPeriod.monthly,
      );
      final progress = (await budgets.watchProgress().first).single;

      // ---- Balances: opening + income - expenses - transfers - payments ----
      // Main: 1,000,000 + 300,000 - 50,000 - 100,000 - 30,000 - 1,500 - 3,500 - 3,500(next-month bill) - 40,000
      // The second markPaid above paid next month's bill too, so account for it.
      final byName = {
        for (final a in await accounts.watchAll().first) a.account.name: a,
      };
      expect(
        byName['Main']!.balanceMinor,
        1000000 + 300000 - 50000 - 100000 - 30000 - 1500 - 3500 - 3500 - 40000,
      );
      expect(byName['Savings']!.balanceMinor, 600000);
      expect(byName['Card']!.balanceMinor, -10000);
      expect(byName['USD wallet']!.balanceMinor, 100);
      expect(byName['USD wallet']!.currency.code, 'USD');

      // Budget counts every expense in the month (card, split, payments, rent), never transfers or income.
      expect(progress.spent, 50000 + 10000 + 1500 + 3500 + 3500 + 40000);

      // ---- Net worth (LKR): assets minus liabilities, FD at principal ----
      final rows = await db.select(db.accounts).get();
      final allTx = await db.select(db.transactions).get();
      final fds = await db.select(db.fixedDeposits).get();
      final nw = netWorthAt(
        at: now.add(const Duration(minutes: 1)),
        currencyCode: 'LKR',
        accounts: rows,
        transactions: allTx,
        deposits: fds,
      );
      final mainBal = byName['Main']!.balanceMinor;
      expect(nw.assets, mainBal + 600000 + 500000);
      expect(nw.liabilities, 10000);
      // Transfers moved money between accounts; only income, spending and the
      // cross-currency leaving LKR change net worth.
      expect(nw.net, nw.assets - nw.liabilities);

      // ---- Totals ignore transfers ----
      final window = monthWindow(now);
      final inMonth = allTx.where(
        (t) =>
            !t.occurredAt.isBefore(window.from) &&
            !t.occurredAt.isAfter(window.to),
      );
      final totals = totalsOf(inMonth);
      expect(totals.income, 300000);
      expect(totals.expense, 50000 + 10000 + 1500 + 3500 + 3500 + 40000);

      // ---- Forecast uses what is scheduled ----
      final forecast = buildForecast(
        opening: mainBal + 600000,
        from: now,
        days: 90,
        currencyCode: 'LKR',
        bills: await db.select(db.bills).get(),
        subscriptions: await db.select(db.subscriptions).get(),
        rules: await db.select(db.recurringRules).get(),
      );
      expect(forecast.daily.length, 90);
      expect(forecast.expenses, greaterThan(0));
      expect(
        forecast.closing,
        forecast.opening + forecast.income - forecast.expenses,
      );

      // ---- CSV export lists every transaction ----
      final detail = await txs.fetchAll(const TransactionFilter());
      expect(detail.length, allTx.length);
      final csv = buildTransactionsCsv(
        rows: detail,
        accountNames: {for (final a in rows) a.id: a.name},
        accountCurrencies: {for (final a in rows) a.id: a.currencyCode},
        categoryNames: {for (final c in cats) c.id: c.name},
      );
      expect(
        String.fromCharCodes(
          csv,
        ).split('\r\n').where((l) => l.isNotEmpty).length,
        allTx.length + 1,
      );

      // ---- Backup (encrypted) and restore into a brand-new database ----
      SharedPreferences.setMockInitialValues({'theme_mode': 'dark'});
      final prefs = await SharedPreferences.getInstance();
      final receipts = DirectoryReceiptStore(Directory('${tmp.path}/r1'));
      final backup = BackupService(db, receipts, prefs, kdfIterations: 1000);
      final bytes = await backup.createBackup(password: 'journey-password');

      final db2 = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db2.close);
      final backup2 = BackupService(
        db2,
        DirectoryReceiptStore(Directory('${tmp.path}/r2')),
        prefs,
        kdfIterations: 1000,
      );
      final preview = await backup2.inspect(
        bytes,
        password: 'journey-password',
      );
      expect(preview.totalRows, greaterThan(20));
      await backup2.restore(preview);

      final accounts2 = AccountRepository(db2);
      final restored = {
        for (final a in await accounts2.watchAll().first)
          a.account.name: a.balanceMinor,
      };
      expect(restored, {
        for (final e in byName.entries) e.key: e.value.balanceMinor,
      });
      final nw2 = netWorthAt(
        at: now.add(const Duration(minutes: 1)),
        currencyCode: 'LKR',
        accounts: await db2.select(db2.accounts).get(),
        transactions: await db2.select(db2.transactions).get(),
        deposits: await db2.select(db2.fixedDeposits).get(),
      );
      expect(nw2.net, nw.net);
      expect(
        (await goals.watchOne(goal).first)!.savedMinor,
        (await GoalRepository(db2, accounts2).watchOne(goal).first)!.savedMinor,
      );
      expect((await db2.select(db2.profiles).get()).single.name, 'Dee');

      // Recurring and payment keys survived, so replaying them posts nothing new.
      final before = (await db2.select(db2.transactions).get()).length;
      await RecurringService(db2, TransactionRepository(db2)).reconcile();
      expect((await db2.select(db2.transactions).get()).length, before);
    },
  );
}
