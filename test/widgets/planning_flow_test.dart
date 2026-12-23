import 'dart:async';

import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/budgets/data/budget_repository.dart';
import 'package:expenso_v2/features/budgets/domain/budget_calculations.dart';
import 'package:expenso_v2/features/budgets/presentation/budget_detail_screen.dart';
import 'package:expenso_v2/features/budgets/presentation/budget_form_screen.dart';
import 'package:expenso_v2/features/budgets/presentation/budgets_screen.dart';
import 'package:expenso_v2/features/savings_goals/data/goal_repository.dart';
import 'package:expenso_v2/features/savings_goals/presentation/goal_detail_screen.dart';
import 'package:expenso_v2/features/savings_goals/presentation/goal_form_screen.dart';
import 'package:expenso_v2/features/savings_goals/presentation/goals_screen.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

void main() {
  late String wallet;
  late String groceries;

  Future<RealDbApp> open(WidgetTester tester, {String home = 'budgets'}) =>
      RealDbApp.open(
        tester,
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) =>
                home == 'budgets' ? const BudgetsScreen() : const GoalsScreen(),
          ),
          GoRoute(
            path: '/budgets/new',
            builder: (_, _) => const BudgetFormScreen(),
          ),
          GoRoute(
            path: '/budgets/:id',
            builder: (_, s) =>
                BudgetDetailScreen(budgetId: s.pathParameters['id']!),
          ),
          GoRoute(
            path: '/goals/new',
            builder: (_, _) => const GoalFormScreen(),
          ),
          GoRoute(
            path: '/goals/:id',
            builder: (_, s) =>
                GoalDetailScreen(goalId: s.pathParameters['id']!),
          ),
          GoRoute(
            path: '/transactions',
            builder: (_, _) => const Scaffold(body: Text('TX LIST')),
          ),
        ],
        seed: (db) async {
          wallet = await RealDbApp.seedAccount(db, opening: 5000000);
          groceries = (await db.select(db.categories).get())
              .firstWhere((c) => c.name == 'Food & Dining')
              .id;
        },
      );

  Future<void> save(WidgetTester tester, RealDbApp app) async {
    final b = find.widgetWithText(FilledButton, 'Save');
    await tester.scrollUntilVisible(
      b,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(b);
    await app.settle();
  }

  group('budgets', () {
    realDbTest('the list invites a first budget', (tester) async {
      await open(tester);
      expect(find.textContaining('No budgets'), findsOneWidget);
    });

    realDbTest('creates an overall monthly budget', (tester) async {
      final app = await open(tester);
      unawaited(app.router.push<void>('/budgets/new'));
      await app.settle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Name'),
        'Everything',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Limit (LKR)'),
        '60,000',
      );
      await save(tester, app);
      final plans = await app.run(
        () => app.db.select(app.db.budgetPlans).get(),
      );
      expect(plans.single.name, 'Everything');
      expect(plans.single.limitMinor, 6000000);
      expect(plans.single.categoryId, isNull);
      expect(find.text('Everything'), findsOneWidget);
    });

    realDbTest('a zero or empty limit is refused with a reason', (
      tester,
    ) async {
      final app = await open(tester);
      unawaited(app.router.push<void>('/budgets/new'));
      await app.settle();
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Zero');
      await save(tester, app);
      expect(find.text('Enter an amount.'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Limit (LKR)'),
        '0',
      );
      await save(tester, app);
      expect(find.textContaining('greater than zero'), findsOneWidget);
      expect(
        await app.run(() => app.db.select(app.db.budgetPlans).get()),
        isEmpty,
      );
    });

    realDbTest('a budget with no name is refused', (tester) async {
      final app = await open(tester);
      unawaited(app.router.push<void>('/budgets/new'));
      await app.settle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Limit (LKR)'),
        '500',
      );
      await save(tester, app);
      expect(find.text('Enter a budget name.'), findsOneWidget);
    });

    realDbTest('spending moves the progress and the detail page agrees', (
      tester,
    ) async {
      late String id;
      final app = await open(tester);
      await app.write(() async {
        id = await BudgetRepository(app.db).create(
          name: 'Food',
          limitMinor: 1000000,
          currencyCode: 'LKR',
          period: BudgetPeriod.monthly,
          categoryId: groceries,
        );
        await TransactionRepository(app.db).add(
          TransactionInput(
            type: 'expense',
            amountMinor: 250000,
            currencyCode: 'LKR',
            accountId: wallet,
            categoryId: groceries,
            occurredAt: DateTime.now(),
          ),
        );
      });
      await app.settle();
      expect(find.textContaining('Food'), findsWidgets);
      expect(find.textContaining('25%'), findsWidgets);
      unawaited(app.router.push<void>('/budgets/$id'));
      await app.settle();
      expect(find.textContaining('2,500.00'), findsWidgets);
      expect(find.textContaining('10,000.00'), findsWidgets);
      expect(find.text('View matching transactions'), findsOneWidget);
    });
  });

  group('goals', () {
    realDbTest('creates a goal with a target', (tester) async {
      final app = await open(tester, home: 'goals');
      unawaited(app.router.push<void>('/goals/new'));
      await app.settle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Goal name'),
        'Laptop',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Target amount (LKR)'),
        '400000',
      );
      await save(tester, app);
      final goals = await app.run(
        () => app.db.select(app.db.savingsGoals).get(),
      );
      expect(goals.single.name, 'Laptop');
      expect(goals.single.targetMinor, 40000000);
      expect(find.text('Laptop'), findsOneWidget);
    });

    realDbTest('a goal without a positive target is refused', (tester) async {
      final app = await open(tester, home: 'goals');
      unawaited(app.router.push<void>('/goals/new'));
      await app.settle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Goal name'),
        'Nothing',
      );
      await save(tester, app);
      expect(find.text('Enter an amount.'), findsOneWidget);
      expect(
        await app.run(() => app.db.select(app.db.savingsGoals).get()),
        isEmpty,
      );
    });

    realDbTest('contributing and withdrawing keep to the rules', (
      tester,
    ) async {
      late String id;
      final app = await open(tester, home: 'goals');
      await app.write(() async {
        id = await app.container
            .read(goalRepositoryProvider)
            .create(name: 'Trip', targetMinor: 1000000, currencyCode: 'LKR');
      });
      unawaited(app.router.push<void>('/goals/$id'));
      await app.settle();

      Future<void> entry(String button, String amount) async {
        await tester.tap(find.text(button));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, amount);
        await tester.tap(find.widgetWithText(TextButton, 'Save'));
        await app.settle();
      }

      await entry('Contribute', '3000');
      await tester.pump(const Duration(seconds: 1));
      var entries = await app.run(
        () => app.db.select(app.db.goalContributions).get(),
      );
      expect(entries.single.amountMinor, 300000);

      // Cannot withdraw more than is saved; the dialog stays open with a reason.
      await tester.tap(find.text('Withdraw'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '5000');
      await tester.tap(find.widgetWithText(TextButton, 'Save'));
      await app.settle();
      expect(find.textContaining('more than is saved'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));

      await entry('Withdraw', '1000');
      await tester.pump(const Duration(seconds: 1));
      entries = await app.run(
        () => app.db.select(app.db.goalContributions).get(),
      );
      expect(entries.map((e) => e.amountMinor).toList()..sort(), [
        -100000,
        300000,
      ]);

      // Money set aside does not touch any account balance.
      final accounts = await app.run(
        () => AccountRepository(app.db).watchAll().first,
      );
      expect(accounts.single.balanceMinor, 5000000);
    });
  });
}
