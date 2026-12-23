import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/savings_automation/data/automation_service.dart';
import 'package:expenso_v2/features/savings_automation/domain/automation_rules.dart';
import 'package:expenso_v2/features/savings_automation/presentation/automation_screen.dart';
import 'package:expenso_v2/features/savings_goals/data/goal_repository.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

void main() {
  Future<RealDbApp> open(WidgetTester tester, {bool goal = true}) =>
      RealDbApp.open(
        tester,
        routes: [
          GoRoute(path: '/', builder: (_, _) => const AutomationScreen()),
        ],
        seed: (db) async {
          await RealDbApp.seedAccount(db);
          if (goal) {
            await GoalRepository(
              db,
              AccountRepository(db),
            ).create(name: 'Holiday', targetMinor: 500000, currencyCode: 'LKR');
          }
        },
      );

  realDbTest('a rule needs a goal first', (tester) async {
    final app = await open(tester, goal: false);
    expect(find.text('No rules yet'), findsOneWidget);
    await tester.tap(find.text('Add rule'));
    await tester.pump();
    expect(find.text('Create a savings goal first.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(
      await app.run(() => app.db.select(app.db.savingsRules).get()),
      isEmpty,
    );
  });

  realDbTest('add, validate, toggle a rule', (tester) async {
    final app = await open(tester);
    await tester.tap(find.text('Add rule'));
    await app.settle();
    expect(find.text('New savings rule'), findsOneWidget);

    // Percentage out of range is refused, the dialog stays open.
    await tester.enterText(find.byType(TextField).last, '150');
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await app.settle();
    expect(find.textContaining('between 0 and 100'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, '10');
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await app.settle();
    final rules = await app.run(() => app.db.select(app.db.savingsRules).get());
    expect(rules.single.percentBp, 1000);
    expect(rules.single.requireApproval, isTrue);
    expect(find.textContaining('10% of each income'), findsOneWidget);
    expect(find.textContaining('asks first'), findsOneWidget);

    await tester.tap(find.byType(SwitchListTile).first);
    await app.settle();
    expect(
      (await app.run(
        () => app.db.select(app.db.savingsRules).get(),
      )).single.enabled,
      isFalse,
    );
  });

  realDbTest('a fixed-amount rule can be added and cancelled', (tester) async {
    final app = await open(tester);
    await tester.tap(find.text('Add rule'));
    await app.settle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fixed amount per income').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'abc');
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await app.settle();
    expect(
      await app.run(() => app.db.select(app.db.savingsRules).get()),
      isEmpty,
    );
    await tester.enterText(find.byType(TextField).last, '250');
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await app.settle();
    final r = (await app.run(
      () => app.db.select(app.db.savingsRules).get(),
    )).single;
    expect(r.valueMinor, 25000);
  });

  realDbTest('a pending allocation can be approved or dismissed', (
    tester,
  ) async {
    final app = await open(tester);
    final goal = (await app.run(
      () => app.db.select(app.db.savingsGoals).get(),
    )).single;
    final svc = SavingsAutomationService(
      app.db,
      GoalRepository(app.db, AccountRepository(app.db)),
    );
    await app.write(
      () => svc.addRule(
        goalId: goal.id,
        type: RuleType.percentIncome,
        percentBp: 1000,
      ),
    );
    final acc = (await app.run(
      () => app.db.select(app.db.accounts).get(),
    )).single;
    final cat = (await app.run(
      () => app.db.select(app.db.categories).get(),
    )).firstWhere((c) => c.kind == 'income');
    Future<void> income(int minor) async {
      final id = await app.write(
        () => TransactionRepository(app.db).add(
          TransactionInput(
            type: 'income',
            amountMinor: minor,
            currencyCode: 'LKR',
            accountId: acc.id,
            categoryId: cat.id,
            occurredAt: DateTime.now(),
          ),
        ),
      );
      await app.write(() => svc.processTransaction(id));
    }

    await income(100000);
    await income(200000);
    await app.settle();
    expect(find.text('Waiting for your approval'), findsOneWidget);

    await tester.tap(find.byTooltip('Approve').first);
    await app.settle();
    await tester.tap(find.byTooltip('Dismiss').first);
    await app.settle();
    final allocs = await app.run(
      () => app.db.select(app.db.ruleAllocations).get(),
    );
    expect(allocs.map((a) => a.status).toSet(), {'applied', 'dismissed'});
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Waiting for your approval'), findsNothing);
  });
}
