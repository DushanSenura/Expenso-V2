import 'dart:async';

import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/accounts/presentation/account_detail_screen.dart';
import 'package:expenso_v2/features/accounts/presentation/account_form_screen.dart';
import 'package:expenso_v2/features/accounts/presentation/accounts_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

void main() {
  late String walletId;

  Future<RealDbApp> open(WidgetTester tester, {bool seed = true}) =>
      RealDbApp.open(
        tester,
        routes: [
          GoRoute(path: '/', builder: (_, _) => const AccountsScreen()),
          GoRoute(
            path: '/accounts/new',
            builder: (_, _) => const AccountFormScreen(),
          ),
          GoRoute(
            path: '/accounts/:id',
            builder: (_, s) =>
                AccountDetailScreen(accountId: s.pathParameters['id']!),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (_, s) =>
                    AccountFormScreen(accountId: s.pathParameters['id']),
              ),
            ],
          ),
          GoRoute(
            path: '/transactions/new',
            builder: (_, _) => const Scaffold(body: Text('NEW TX')),
          ),
        ],
        seed: (db) async {
          if (!seed) return;
          walletId = await RealDbApp.seedAccount(db, name: 'Wallet');
          await RealDbApp.seedAccount(
            db,
            name: 'Savings',
            type: 'savings',
            opening: 2500000,
          );
        },
      );

  Future<void> fillAndSave(
    WidgetTester tester,
    RealDbApp app, {
    required String name,
    String? opening,
  }) async {
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Account name'),
      name,
    );
    if (opening != null) {
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Opening balance (LKR)'),
        opening,
      );
    }
    final save = find.widgetWithText(FilledButton, 'Save');
    await tester.scrollUntilVisible(
      save,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(save);
    await app.settle();
  }

  realDbTest('lists accounts with their balances', (tester) async {
    await open(tester);
    expect(find.text('Wallet'), findsOneWidget);
    expect(find.text('Savings'), findsOneWidget);
    expect(find.textContaining('1,000.00'), findsWidgets);
    expect(find.textContaining('25,000.00'), findsWidgets);
  });

  realDbTest('an empty state invites the first account', (tester) async {
    await open(tester, seed: false);
    expect(find.text('Add account'), findsWidgets);
  });

  realDbTest('creates an account with an opening balance', (tester) async {
    final app = await open(tester);
    unawaited(app.router.push<void>('/accounts/new'));
    await app.settle();
    await fillAndSave(tester, app, name: 'Travel fund', opening: '1,234.50');
    expect(find.text('Travel fund'), findsOneWidget);
    final rows = await app.run(() => app.db.select(app.db.accounts).get());
    final a = rows.firstWhere((r) => r.name == 'Travel fund');
    expect(a.openingBalanceMinor, 123450);
    expect(a.currencyCode, 'LKR');
  });

  realDbTest('a blank name is refused', (tester) async {
    final app = await open(tester);
    unawaited(app.router.push<void>('/accounts/new'));
    await app.settle();
    await fillAndSave(tester, app, name: '   ');
    expect(find.text('New account'), findsOneWidget);
    expect(
      await app.run(() => app.db.select(app.db.accounts).get()),
      hasLength(2),
    );
  });

  realDbTest('a duplicate name is refused with a reason', (tester) async {
    final app = await open(tester);
    unawaited(app.router.push<void>('/accounts/new'));
    await app.settle();
    await fillAndSave(tester, app, name: 'wallet');
    expect(find.text('New account'), findsOneWidget);
    expect(find.textContaining('already'), findsOneWidget);
    expect(
      await app.run(() => app.db.select(app.db.accounts).get()),
      hasLength(2),
    );
  });

  realDbTest('a nonsense opening balance is refused', (tester) async {
    final app = await open(tester);
    unawaited(app.router.push<void>('/accounts/new'));
    await app.settle();
    await fillAndSave(tester, app, name: 'Odd', opening: '12.345');
    expect(find.text('New account'), findsOneWidget);
    expect(find.textContaining('decimal places'), findsOneWidget);
    expect(
      await app.run(() => app.db.select(app.db.accounts).get()),
      hasLength(2),
    );
  });

  realDbTest('editing renames the account', (tester) async {
    final app = await open(tester);
    unawaited(app.router.push<void>('/accounts/$walletId/edit'));
    await app.settle();
    expect(find.text('Edit account'), findsOneWidget);
    await fillAndSave(tester, app, name: 'Pocket');
    final rows = await app.run(() => app.db.select(app.db.accounts).get());
    expect(rows.map((r) => r.name), containsAll(['Pocket', 'Savings']));
    expect(rows.map((r) => r.name), isNot(contains('Wallet')));
  });

  realDbTest('the account page shows the balance and offers actions', (
    tester,
  ) async {
    final app = await open(tester);
    unawaited(app.router.push<void>('/accounts/$walletId'));
    await app.settle();
    expect(find.textContaining('1,000.00'), findsWidgets);
    expect(find.byTooltip('Add transaction'), findsOneWidget);
    await tester.tap(find.byTooltip('Add transaction'));
    await tester.pumpAndSettle();
    expect(find.text('NEW TX'), findsOneWidget);
  });

  realDbTest('opening balance can be adjusted and the ledger follows', (
    tester,
  ) async {
    final app = await open(tester);
    unawaited(app.router.push<void>('/accounts/$walletId'));
    await app.settle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adjust opening balance'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '2000');
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await app.settle();
    await tester.pump(const Duration(seconds: 1)); // dialog controller cleanup
    final list = await app.run(
      () => app.container.read(allAccountsProvider.future),
    );
    expect(
      list.firstWhere((a) => a.account.id == walletId).balanceMinor,
      200000,
    );
    final audits = await app.run(() => app.db.select(app.db.auditLogs).get());
    expect(audits.any((a) => a.action == 'adjust_opening_balance'), isTrue);
  });
}
