import 'dart:async';

import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/bills/data/bill_repository.dart';
import 'package:expenso_v2/features/bills/data/payment_recorder.dart';
import 'package:expenso_v2/features/bills/presentation/bills_screen.dart';
import 'package:expenso_v2/features/bills/presentation/obligation_detail_screen.dart';
import 'package:expenso_v2/features/bills/presentation/obligation_form_screen.dart';
import 'package:expenso_v2/features/subscriptions/presentation/subscriptions_screen.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

void main() {
  late String wallet;

  Future<RealDbApp> open(
    WidgetTester tester, {
    bool seed = true,
  }) => RealDbApp.open(
    tester,
    routes: [
      GoRoute(path: '/', builder: (_, _) => const BillsScreen()),
      GoRoute(
        path: '/bills/new',
        builder: (_, _) => const ObligationFormScreen(kind: 'bill'),
      ),
      GoRoute(
        path: '/bills/:id',
        builder: (_, s) =>
            ObligationDetailScreen(kind: 'bill', id: s.pathParameters['id']!),
      ),
      GoRoute(path: '/subs', builder: (_, _) => const SubscriptionsScreen()),
      GoRoute(
        path: '/subscriptions/new',
        builder: (_, _) => const ObligationFormScreen(kind: 'subscription'),
      ),
    ],
    seed: (db) async {
      wallet = await RealDbApp.seedAccount(
        db,
        name: 'Bank',
        type: 'bank',
        opening: 5000000,
      );
    },
  );

  Future<void> fill(WidgetTester tester, String label, String text) async {
    await tester.enterText(find.widgetWithText(TextField, label), text);
    await tester.pump();
  }

  realDbTest('bills: empty list, create one-off, validation', (tester) async {
    final app = await open(tester);
    expect(find.textContaining('No bills'), findsOneWidget);
    unawaited(app.router.push<void>('/bills/new'));
    await app.settle();

    // Nothing entered: a clear message, nothing saved.
    await tester.tap(find.text('Save'));
    await app.settle();
    expect(await app.run(() => app.db.select(app.db.bills).get()), isEmpty);
    expect(find.byType(ObligationFormScreen), findsOneWidget);

    await fill(tester, 'Bill name', 'Water');
    await fill(tester, 'Amount (LKR)', '2500.00');
    await tester.tap(find.text('Save'));
    await app.settle();
    final bills = await app.run(() => app.db.select(app.db.bills).get());
    expect(bills.single.name, 'Water');
    expect(bills.single.amountMinor, 250000);
    expect(bills.single.recurrence, 'none');
    expect(find.text('Water'), findsOneWidget);
  });

  realDbTest('paying a bill records the expense and marks it paid', (
    tester,
  ) async {
    final app = await open(tester);
    final id = await app.write(
      () =>
          BillRepository(
            app.db,
            PaymentRecorder(app.db, TransactionRepository(app.db)),
          ).create(
            name: 'Electricity',
            amountMinor: 450000,
            currencyCode: 'LKR',
            dueDate: DateTime.now().add(const Duration(days: 2)),
            accountId: wallet,
          ),
    );
    await app.settle();
    await tester.tap(find.text('Electricity'));
    await app.settle();
    await tester.tap(find.text('Mark as paid'));
    await app.settle();
    await tester.tap(find.text('Confirm'));
    await app.settle();
    await tester.pump(const Duration(seconds: 1));

    final bill = await app.run(
      () => (app.db.select(
        app.db.bills,
      )..where((b) => b.id.equals(id))).getSingle(),
    );
    expect(bill.nextDue, isNull, reason: 'one-off bill is settled');
    final accounts = await app.run(
      () => AccountRepository(app.db).watchAll().first,
    );
    expect(accounts.single.balanceMinor, 5000000 - 450000);
    expect(find.text('Mark as paid'), findsNothing);
    expect(find.textContaining('Payment history'), findsOneWidget);
  });

  realDbTest('paying without recording an expense leaves the balance', (
    tester,
  ) async {
    final app = await open(tester);
    await app.write(
      () =>
          BillRepository(
            app.db,
            PaymentRecorder(app.db, TransactionRepository(app.db)),
          ).create(
            name: 'Rent',
            amountMinor: 100000,
            currencyCode: 'LKR',
            dueDate: DateTime.now(),
            accountId: wallet,
          ),
    );
    await app.settle();
    await tester.tap(find.text('Rent'));
    await app.settle();
    await tester.tap(find.text('Mark as paid'));
    await app.settle();
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.tap(find.text('Confirm'));
    await app.settle();
    await tester.pump(const Duration(seconds: 1));
    final accounts = await app.run(
      () => AccountRepository(app.db).watchAll().first,
    );
    expect(accounts.single.balanceMinor, 5000000);
    expect(
      await app.run(() => app.db.select(app.db.obligationPayments).get()),
      hasLength(1),
    );
  });

  realDbTest('subscriptions: create a monthly service', (tester) async {
    final app = await open(tester);
    unawaited(app.router.push<void>('/subscriptions/new'));
    await app.settle();
    await fill(tester, 'Service name', 'Music');
    await fill(tester, 'Amount (LKR)', '990.00');
    await tester.tap(find.text('Save'));
    await app.settle();
    final subs = await app.run(() => app.db.select(app.db.subscriptions).get());
    expect(subs.single.name, 'Music');
    expect(subs.single.amountMinor, 99000);
    expect(subs.single.cycle, 'monthly');
  });
}
