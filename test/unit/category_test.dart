import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/errors/finance_exception.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/categories/data/category_repository.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late CategoryRepository cats;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    cats = CategoryRepository(db);
  });
  tearDown(() => db.close());

  test('add rejects blank and duplicate names (case-insensitive)', () async {
    await cats.add(name: 'Pets', kind: 'expense', color: 1, iconKey: 'pets');
    await expectLater(
      cats.add(name: 'pets', kind: 'expense', color: 1, iconKey: 'pets'),
      throwsA(isA<FinanceException>()),
    );
    await expectLater(
      cats.add(name: '  ', kind: 'expense', color: 1, iconKey: 'pets'),
      throwsA(isA<FinanceException>()),
    );
    // Same name under the other kind is allowed.
    await cats.add(name: 'Pets', kind: 'income', color: 1, iconKey: 'pets');
  });

  test(
    'rename cannot collide with another category, but may keep its own',
    () async {
      final a = await cats.add(
        name: 'A',
        kind: 'expense',
        color: 1,
        iconKey: 'x',
      );
      await cats.add(name: 'B', kind: 'expense', color: 1, iconKey: 'x');
      await expectLater(
        cats.update(a, name: 'b', color: 2, iconKey: 'x'),
        throwsA(isA<FinanceException>()),
      );
      await cats.update(
        a,
        name: 'A',
        color: 5,
        iconKey: 'y',
      ); // own name is fine
      final row = await (db.select(
        db.categories,
      )..where((c) => c.id.equals(a))).getSingle();
      expect(row.colorValue, 5);
    },
  );

  test('archiving keeps historical transactions and is audited', () async {
    final cat = await cats.add(
      name: 'Gym',
      kind: 'expense',
      color: 1,
      iconKey: 'x',
    );
    final accounts = AccountRepository(db);
    final txs = TransactionRepository(db);
    final acct = await accounts.create(
      name: 'A',
      type: 'cash',
      currency: Currency.lkr,
      openingBalanceMinor: 10000,
    );
    final id = await txs.add(
      TransactionInput(
        type: 'expense',
        amountMinor: 1000,
        currencyCode: 'LKR',
        accountId: acct,
        categoryId: cat,
        occurredAt: DateTime(2026, 3, 1),
      ),
    );
    await cats.setArchived(cat, true);
    expect((await txs.getDetail(id)).tx.categoryId, cat);
    expect((await cats.watchAll().first).any((c) => c.id == cat), isFalse);
    final all = await cats.watchAll(includeArchived: true).first;
    expect(all.firstWhere((c) => c.id == cat).isArchived, isTrue);
    final actions = (await db.select(db.auditLogs).get()).map((l) => l.action);
    expect(actions, containsAll(['create', 'archive']));
  });
}
