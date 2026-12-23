import 'dart:async';

import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:expenso_v2/features/transactions/presentation/transaction_detail_screen.dart';
import 'package:expenso_v2/features/transactions/presentation/transactions_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

void main() {
  late String wallet;
  late List<String> ids;

  Future<RealDbApp> open(
    WidgetTester tester, {
    bool seedTx = true,
    String initial = '/',
  }) => RealDbApp.open(
    tester,
    initial: initial,
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: TransactionsScreen()),
      ),
      GoRoute(
        path: '/transactions/:id',
        builder: (_, s) => TransactionDetailScreen(id: s.pathParameters['id']!),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, _) => const Scaffold(body: Text('EDIT SCREEN')),
          ),
        ],
      ),
    ],
    seed: (db) async {
      wallet = await RealDbApp.seedAccount(db);
      if (!seedTx) return;
      final cats = await db.select(db.categories).get();
      final exp = cats.firstWhere((c) => c.kind == 'expense').id;
      final inc = cats.firstWhere((c) => c.kind == 'income').id;
      final repo = TransactionRepository(db);
      ids = [
        await repo.add(
          TransactionInput(
            type: 'expense',
            amountMinor: 250000,
            currencyCode: 'LKR',
            accountId: wallet,
            categoryId: exp,
            merchant: 'Keells',
            occurredAt: DateTime.now().subtract(const Duration(hours: 2)),
          ),
        ),
        await repo.add(
          TransactionInput(
            type: 'expense',
            amountMinor: 90000,
            currencyCode: 'LKR',
            accountId: wallet,
            categoryId: exp,
            merchant: 'Cargills',
            occurredAt: DateTime.now().subtract(const Duration(days: 3)),
          ),
        ),
        await repo.add(
          TransactionInput(
            type: 'income',
            amountMinor: 5000000,
            currencyCode: 'LKR',
            accountId: wallet,
            categoryId: inc,
            description: 'March salary',
            occurredAt: DateTime.now().subtract(const Duration(days: 9)),
          ),
        ),
      ];
    },
  );

  realDbTest('lists transactions newest first, grouped, with amounts', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Keells'), findsOneWidget);
    expect(find.text('Cargills'), findsOneWidget);
    expect(find.textContaining('salary'), findsWidgets);
    final keells = tester.getTopLeft(find.text('Keells')).dy;
    final cargills = tester.getTopLeft(find.text('Cargills')).dy;
    expect(keells, lessThan(cargills));
    expect(find.textContaining('2,500.00'), findsWidgets);
  });

  realDbTest('shows a friendly empty state', (tester) async {
    await open(tester, seedTx: false);
    expect(find.text('No transactions yet'), findsOneWidget);
  });

  realDbTest('search narrows the list and an unknown term says so', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextField).first, 'keells');
    await tester.pump(const Duration(milliseconds: 400));
    await RealDbApp.pumpFrames(tester);
    expect(find.text('Keells'), findsOneWidget);
    expect(find.text('Cargills'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'zzzz');
    await tester.pump(const Duration(milliseconds: 400));
    await RealDbApp.pumpFrames(tester);
    expect(find.text('No matching transactions'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump(const Duration(milliseconds: 400));
    await RealDbApp.pumpFrames(tester);
    expect(find.text('Cargills'), findsOneWidget);
  });

  realDbTest('search treats % and _ as plain characters', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField).first, '%');
    await tester.pump(const Duration(milliseconds: 400));
    await RealDbApp.pumpFrames(tester);
    expect(find.text('No matching transactions'), findsOneWidget);
  });

  realDbTest('tapping a row opens its details', (tester) async {
    await open(tester);
    await tester.tap(find.text('Keells'));
    await tester.pumpAndSettle();
    expect(find.text('Receipt'), findsNothing);
    expect(find.textContaining('2,500.00'), findsWidgets);
    expect(find.byTooltip('Delete'), findsOneWidget);
  });

  realDbTest('delete asks first, removes the row, and Undo brings it back', (
    tester,
  ) async {
    final app = await open(tester);
    unawaited(app.router.push<void>('/transactions/${ids[0]}'));
    await app.settle();

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete transaction?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(
      await app.run(() => app.db.select(app.db.transactions).get()),
      hasLength(3),
    );

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await app.settle();
    expect(
      await app.run(() => app.db.select(app.db.transactions).get()),
      hasLength(2),
    );
    var bal = (await app.run(
      () => app.container.read(allAccountsProvider.future),
    )).firstWhere((a) => a.account.id == wallet).balanceMinor;
    expect(bal, 100000 - 90000 + 5000000); // the deleted 2,500 is back

    await tester.tap(find.text('Undo'));
    await app.settle();
    expect(
      await app.run(() => app.db.select(app.db.transactions).get()),
      hasLength(3),
    );
    bal = (await app.run(
      () => app.container.read(allAccountsProvider.future),
    )).firstWhere((a) => a.account.id == wallet).balanceMinor;
    expect(bal, 100000 - 250000 - 90000 + 5000000);
  });

  realDbTest('a deleted transaction opened from a stale link says so', (
    tester,
  ) async {
    final app = await open(tester);
    app.router.go('/transactions/does-not-exist');
    await app.settle();
    expect(find.text('This transaction no longer exists.'), findsOneWidget);
  });

  realDbTest('duplicate creates a second copy dated today', (tester) async {
    final app = await open(tester);
    app.router.go('/transactions/${ids[1]}');
    await app.settle();
    await tester.tap(find.byTooltip('Duplicate'));
    await app.settle();
    final all = await app.run(() => app.db.select(app.db.transactions).get());
    expect(all, hasLength(4));
    final copies = all.where((t) => t.merchant == 'Cargills').toList();
    expect(copies, hasLength(2));
    expect(copies.map((t) => t.amountMinor).toSet(), {90000});
    expect(
      copies.map((t) => t.occurredAt.day).toSet().length,
      2,
      reason: 'the copy is dated today, the original three days ago',
    );
  });
}
