import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:expenso_v2/features/transactions/presentation/transaction_form_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

/// Drives the transaction form against a real in-memory database.
void main() {
  late String wallet;
  late String bank;

  Future<RealDbApp> open(
    WidgetTester tester, {
    bool accounts = true,
    Widget Function(BuildContext)? form,
  }) async {
    final app = await RealDbApp.open(
      tester,
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('HOME')),
        ),
        GoRoute(
          path: '/form',
          builder: (c, _) => form?.call(c) ?? const TransactionFormScreen(),
        ),
        GoRoute(
          path: '/accounts/new',
          builder: (_, _) => const Scaffold(body: Text('NEW ACCOUNT')),
        ),
      ],
      seed: (db) async {
        if (!accounts) return;
        wallet = await RealDbApp.seedAccount(db, name: 'Wallet');
        bank = await RealDbApp.seedAccount(
          db,
          name: 'Bank',
          type: 'bank',
          opening: 500000,
        );
        await RealDbApp.seedAccount(
          db,
          name: 'Dollars',
          type: 'bank',
          opening: 10000,
          currency: Currency.usd,
        );
      },
    );
    unawaitedPush(app, '/form');
    await app.settle();
    return app;
  }

  Finder save() => find.widgetWithText(FilledButton, 'Save');

  Future<void> tapSave(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      save(),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(save());
  }

  Future<List<Transaction>> rows(RealDbApp app) =>
      app.run(() => app.db.select(app.db.transactions).get());

  realDbTest('adds an expense, returns home and the balance drops', (
    tester,
  ) async {
    final app = await open(tester);
    expect(find.text('New transaction'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '1,500.50');
    await tester.tap(find.text('Bills & Utilities').first);
    await tester.pump();
    await tapSave(tester);
    await app.settle();

    final r = await rows(app);
    expect(r.length, 1);
    expect(r.single.amountMinor, 150050);
    expect(r.single.type, 'expense');
    expect(r.single.accountId, wallet);
    expect(find.text('HOME'), findsOneWidget);
    final balances = await app.run(
      () => app.container.read(accountsProvider.future),
    );
    expect(
      balances.firstWhere((a) => a.account.id == wallet).balanceMinor,
      100000 - 150050,
    );
  });

  realDbTest('an empty amount is refused with a reason and saves nothing', (
    tester,
  ) async {
    final app = await open(tester);
    await tester.tap(find.text('Bills & Utilities').first);
    await tester.pump();
    await tapSave(tester);
    await app.settle();
    expect(find.text('New transaction'), findsOneWidget); // still here
    expect(find.text('Enter an amount.'), findsOneWidget);
    expect(await rows(app), isEmpty);
  });

  realDbTest('an expense needs a category', (tester) async {
    final app = await open(tester);
    await tester.enterText(find.byType(TextField).first, '200');
    await tapSave(tester);
    await app.settle();
    expect(find.text('Choose a category.'), findsOneWidget);
    expect(await rows(app), isEmpty);
  });

  realDbTest('income uses the income categories', (tester) async {
    final app = await open(tester);
    await tester.tap(find.text('Income'));
    await app.settle();
    expect(find.text('Salary'), findsOneWidget);
    expect(find.text('Bills & Utilities'), findsNothing);
    await tester.enterText(find.byType(TextField).first, '75000');
    await tester.tap(find.text('Salary'));
    await tester.pump();
    await tapSave(tester);
    await app.settle();
    final r = (await rows(app)).single;
    expect(r.type, 'income');
    expect(r.amountMinor, 7500000);
  });

  realDbTest('a transfer moves money between two accounts', (tester) async {
    final app = await open(tester);
    await tester.tap(find.text('Transfer'));
    await app.settle();
    await tester.enterText(find.byType(TextField).first, '250');
    await tester.tap(find.byType(DropdownButtonFormField<String>).at(1));
    await app.settle();
    await tester.tap(find.text('Bank').last);
    await app.settle();
    await tapSave(tester);
    await app.settle();
    final r = (await rows(app)).single;
    expect(r.type, 'transfer');
    expect(r.accountId, wallet);
    expect(r.toAccountId, bank);
    expect(r.amountMinor, 25000);
    expect(r.categoryId, isNull);
  });

  realDbTest('a transfer without a destination is refused', (tester) async {
    final app = await open(tester);
    await tester.tap(find.text('Transfer'));
    await app.settle();
    await tester.enterText(find.byType(TextField).first, '250');
    await tapSave(tester);
    await app.settle();
    expect(find.text('Choose a destination account.'), findsOneWidget);
    expect(await rows(app), isEmpty);
  });

  realDbTest('a cross-currency transfer asks for the amount received', (
    tester,
  ) async {
    final app = await open(tester);
    await tester.tap(find.text('Transfer'));
    await app.settle();
    await tester.enterText(find.byType(TextField).first, '30000');
    await tester.tap(find.byType(DropdownButtonFormField<String>).at(1));
    await app.settle();
    await tester.tap(find.text('Dollars').last);
    await app.settle();
    expect(find.textContaining('Amount received (USD)'), findsOneWidget);
    await tapSave(tester);
    await app.settle();
    expect(find.textContaining('Enter the amount received'), findsOneWidget);
    expect(await rows(app), isEmpty);

    await tester.enterText(
      find.widgetWithText(TextField, 'Amount received (USD)'),
      '95',
    );
    await tapSave(tester);
    await app.settle();
    final r = (await rows(app)).single;
    expect(r.toAmountMinor, 9500);
    expect(r.amountMinor, 3000000);
  });

  realDbTest('merchant and tags are saved with the transaction', (
    tester,
  ) async {
    final app = await open(tester);
    await tester.enterText(find.byType(TextField).first, '640');
    await tester.tap(find.text('Bills & Utilities').first);
    await tester.enterText(
      find.widgetWithText(TextField, 'Merchant / payee (optional)'),
      'Corner Shop',
    );
    await tester.scrollUntilVisible(
      find.text('Notes & tags'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Notes & tags'));
    await tester.pump();
    await tester.scrollUntilVisible(
      find.widgetWithText(TextField, 'Add tag'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Add tag'),
      'holiday',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tapSave(tester);
    await app.settle();

    final r = (await rows(app)).single;
    expect(r.merchant, 'Corner Shop');
    final tags = await app.run(() => app.db.select(app.db.tags).get());
    expect(tags.map((e) => e.name), contains('holiday'));
    final merchants = await app.run(
      () => app.db.select(app.db.merchants).get(),
    );
    expect(merchants.map((m) => m.name), ['Corner Shop']);
  });

  realDbTest('editing loads the saved values and updates in place', (
    tester,
  ) async {
    late String id;
    late TransactionDetail detail;
    final app = await RealDbApp.open(
      tester,
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('HOME')),
        ),
        GoRoute(
          path: '/edit',
          builder: (_, _) => TransactionFormScreen(initial: detail),
        ),
      ],
      seed: (db) async {
        wallet = await RealDbApp.seedAccount(db);
        final cat = (await db.select(db.categories).get()).firstWhere(
          (c) => c.kind == 'expense',
        );
        id = await TransactionRepository(db).add(
          TransactionInput(
            type: 'expense',
            amountMinor: 12345,
            currencyCode: 'LKR',
            accountId: wallet,
            categoryId: cat.id,
            merchant: 'Old Name',
            occurredAt: DateTime(2026, 3, 1, 10),
          ),
        );
        detail = await TransactionRepository(db).getDetail(id);
      },
    );
    unawaitedPush(app, '/edit');
    await app.settle();
    expect(find.text('Edit transaction'), findsOneWidget);
    expect(find.text('123.45'), findsOneWidget);
    expect(find.text('Old Name'), findsOneWidget);
    // The type cannot be changed once saved.
    await tester.enterText(find.byType(TextField).first, '200');
    await tester.enterText(
      find.widgetWithText(TextField, 'Merchant / payee (optional)'),
      'New Name',
    );
    final saveChanges = find.widgetWithText(FilledButton, 'Save changes');
    await tester.scrollUntilVisible(
      saveChanges,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(saveChanges);
    await app.settle();
    final all = await app.run(() => app.db.select(app.db.transactions).get());
    expect(all.length, 1);
    expect(all.single.id, id);
    expect(all.single.amountMinor, 20000);
    expect(all.single.merchant, 'New Name');
    expect(all.single.type, 'expense');
  });

  realDbTest('with no accounts it explains and offers to add one', (
    tester,
  ) async {
    await open(tester, accounts: false);
    expect(find.text('Create an account first'), findsOneWidget);
    await tester.tap(find.text('Add account'));
    await tester.pumpAndSettle();
    expect(find.text('NEW ACCOUNT'), findsOneWidget);
  });

  realDbTest('saving twice quickly creates one transaction', (tester) async {
    final app = await open(tester);
    await tester.enterText(find.byType(TextField).first, '99');
    await tester.tap(find.text('Bills & Utilities').first);
    await tester.pump();
    await tester.scrollUntilVisible(
      save(),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(save());
    await tester.tap(save(), warnIfMissed: false);
    await app.settle();
    expect((await rows(app)).length, 1);
  });

  realDbTest('dark theme renders the form without errors', (tester) async {
    await RealDbApp.open(
      tester,
      brightness: Brightness.dark,
      routes: [
        GoRoute(path: '/', builder: (_, _) => const TransactionFormScreen()),
      ],
      seed: (db) async {
        await RealDbApp.seedAccount(db);
      },
    );
    expect(tester.takeException(), isNull);
    expect(find.text('New transaction'), findsOneWidget);
  });
}

/// Push without awaiting: the pushed route completes only when popped.
void unawaitedPush(RealDbApp app, String path) {
  // ignore: discarded_futures
  app.router.push<void>(path);
}
