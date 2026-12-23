import 'dart:async';

import 'package:expenso_v2/features/fixed_deposits/presentation/fd_screens.dart';
import 'package:expenso_v2/features/recurring_transactions/presentation/recurring_detail_screen.dart';
import 'package:expenso_v2/features/recurring_transactions/presentation/recurring_form_screen.dart';
import 'package:expenso_v2/features/recurring_transactions/presentation/recurring_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

void main() {
  Future<RealDbApp> open(
    WidgetTester tester,
    String home,
    Widget Function() screen,
  ) => RealDbApp.open(
    tester,
    initial: home,
    routes: [
      GoRoute(path: '/recurring', builder: (_, _) => const RecurringScreen()),
      GoRoute(
        path: '/recurring/new',
        builder: (_, _) => const RecurringFormScreen(),
      ),
      GoRoute(
        path: '/recurring/:id',
        builder: (_, s) =>
            RecurringDetailScreen(ruleId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/fixed-deposits',
        builder: (_, _) => const FixedDepositsScreen(),
      ),
      GoRoute(
        path: '/fixed-deposits/new',
        builder: (_, _) => const FixedDepositFormScreen(),
      ),
      GoRoute(
        path: '/fixed-deposits/:id',
        builder: (_, s) =>
            FixedDepositDetailScreen(id: s.pathParameters['id']!),
      ),
    ],
    seed: (db) async {
      await RealDbApp.seedAccount(db, name: 'Bank', type: 'bank');
    },
  );

  Future<void> fill(WidgetTester tester, String label, String text) async {
    await tester.enterText(find.widgetWithText(TextField, label), text);
    await tester.pump();
  }

  realDbTest('recurring: a rule needs a category, then it is created', (
    tester,
  ) async {
    final app = await open(tester, '/recurring', () => const SizedBox());
    expect(find.text('No recurring rules'), findsOneWidget);
    unawaited(app.router.push<void>('/recurring/new'));
    await app.settle();
    await fill(tester, 'Name', 'Gym');
    await fill(tester, 'Amount (LKR)', '3500.00');
    await tester.scrollUntilVisible(
      find.text('Save'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Save'));
    await app.settle();
    expect(
      await app.run(() => app.db.select(app.db.recurringRules).get()),
      isEmpty,
      reason: 'no category chosen yet',
    );

    await tester.scrollUntilVisible(
      find.widgetWithText(DropdownButtonFormField<String>, 'Category'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(
      find.widgetWithText(DropdownButtonFormField<String>, 'Category'),
    );
    await app.settle();
    await tester.tap(find.text('Groceries').last);
    await app.settle();
    await tester.scrollUntilVisible(
      find.text('Save'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Save'));
    await app.settle();
    final rules = await app.run(
      () => app.db.select(app.db.recurringRules).get(),
    );
    expect(rules.single.name, 'Gym');
    expect(rules.single.amountMinor, 350000);
    expect(rules.single.frequency, 'monthly');
    expect(find.text('Gym'), findsWidgets);
  });

  realDbTest('fixed deposits: create, list, close and reopen', (tester) async {
    final app = await open(tester, '/fixed-deposits', () => const SizedBox());
    expect(find.text('No fixed deposits'), findsOneWidget);
    unawaited(app.router.push<void>('/fixed-deposits/new'));
    await app.settle();

    // Missing data is refused.
    await tester.scrollUntilVisible(
      find.text('Save'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Save'));
    await app.settle();
    expect(
      await app.run(() => app.db.select(app.db.fixedDeposits).get()),
      isEmpty,
    );

    await tester.scrollUntilVisible(
      find.widgetWithText(TextField, 'Bank / institution'),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await fill(tester, 'Bank / institution', 'Fictional Bank');
    await fill(tester, 'Principal (LKR)', '100000');
    await fill(tester, 'Annual interest rate (%)', '10');
    await tester.scrollUntilVisible(
      find.text('Save'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Save'));
    await app.settle();
    final fds = await app.run(() => app.db.select(app.db.fixedDeposits).get());
    expect(fds.single.institution, 'Fictional Bank');
    expect(fds.single.principalMinor, 10000000);
    expect(fds.single.rateBp, 1000);

    expect(find.text('Fictional Bank'), findsOneWidget);
    await tester.tap(find.text('Fictional Bank'));
    await app.settle();
    expect(find.text('Estimated return'), findsOneWidget);
    await tester.tap(find.byTooltip('Mark as closed'));
    await app.settle();
    expect(
      (await app.run(
        () => app.db.select(app.db.fixedDeposits).get(),
      )).single.status,
      'closed',
    );
    await tester.tap(find.byTooltip('Reopen'));
    await app.settle();
    expect(
      (await app.run(
        () => app.db.select(app.db.fixedDeposits).get(),
      )).single.status,
      'active',
    );
  });
}
