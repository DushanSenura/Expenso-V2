import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/errors/finance_exception.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late AccountRepository accounts;
  late TransactionRepository txs;
  late String expenseCat;
  late String expenseCat2;
  late String incomeCat;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    accounts = AccountRepository(db);
    txs = TransactionRepository(db);
    await db.seedDefaultCategories();
    final cats = await db.select(db.categories).get();
    expenseCat = cats.firstWhere((c) => c.kind == 'expense').id;
    expenseCat2 = cats.lastWhere((c) => c.kind == 'expense').id;
    incomeCat = cats.firstWhere((c) => c.kind == 'income').id;
  });
  tearDown(() => db.close());

  Future<String> acct(
    String name, {
    int opening = 0,
    Currency c = Currency.lkr,
  }) => accounts.create(
    name: name,
    type: 'cash',
    currency: c,
    openingBalanceMinor: opening,
  );

  Future<int> balance(String id) async {
    final all = await accounts.watchAll(includeArchived: true).first;
    return all.firstWhere((a) => a.account.id == id).balanceMinor;
  }

  TransactionInput input(
    String type,
    int amount,
    String account, {
    String? to,
    int? toAmount,
    String? cat,
    String currency = 'LKR',
    List<SplitInput> splits = const [],
    List<String> tags = const [],
    DateTime? at,
    String? merchant,
  }) => TransactionInput(
    type: type,
    amountMinor: amount,
    currencyCode: currency,
    accountId: account,
    toAccountId: to,
    toAmountMinor: toAmount,
    categoryId: type == 'transfer' || splits.isNotEmpty
        ? null
        : (cat ?? (type == 'income' ? incomeCat : expenseCat)),
    occurredAt: at ?? DateTime(2026, 3, 10),
    splits: splits,
    tags: tags,
    merchant: merchant,
  );

  test('balance = opening + income - expense', () async {
    final a = await acct('Cash', opening: 10000);
    await txs.add(input('income', 5000, a));
    await txs.add(input('expense', 1500, a));
    expect(await balance(a), 13500);
  });

  test('transfer moves money without changing the total', () async {
    final a = await acct('A', opening: 10000);
    final b = await acct('B', opening: 500);
    await txs.add(input('transfer', 2500, a, to: b));
    expect(await balance(a), 7500);
    expect(await balance(b), 3000);
    expect(await balance(a) + await balance(b), 10500);
  });

  test(
    'cross-currency transfer credits the recorded received amount',
    () async {
      final a = await acct('LKR', opening: 100000);
      final b = await acct('USD', opening: 0, c: Currency.usd);
      await txs.add(input('transfer', 30000, a, to: b, toAmount: 100));
      expect(await balance(a), 70000);
      expect(await balance(b), 100);
      expect(
        () => txs.add(input('transfer', 100, a, to: b)),
        throwsA(isA<FinanceException>()),
      );
    },
  );

  test('failed transfer leaves no partial writes', () async {
    final a = await acct('A', opening: 1000);
    final auditsBefore = (await db.select(db.auditLogs).get()).length;
    await expectLater(
      txs.add(input('transfer', 100, a, to: a)),
      throwsA(isA<FinanceException>()),
    );
    expect(await db.select(db.transactions).get(), isEmpty);
    expect((await db.select(db.auditLogs).get()).length, auditsBefore);
  });

  test('currency must match account', () async {
    final a = await acct('A');
    expect(
      () => txs.add(input('expense', 100, a, currency: 'USD')),
      throwsA(isA<FinanceException>()),
    );
  });

  test('category kind must match transaction type', () async {
    final a = await acct('A');
    expect(
      () => txs.add(input('expense', 100, a, cat: incomeCat)),
      throwsA(isA<FinanceException>()),
    );
  });

  test('splits must sum to the total and are stored', () async {
    final a = await acct('A', opening: 10000);
    expect(
      () => txs.add(
        input(
          'expense',
          1000,
          a,
          splits: [SplitInput(expenseCat, 400), SplitInput(expenseCat2, 500)],
        ),
      ),
      throwsA(isA<FinanceException>()),
    );
    final id = await txs.add(
      input(
        'expense',
        1000,
        a,
        splits: [SplitInput(expenseCat, 400), SplitInput(expenseCat2, 600)],
      ),
    );
    final d = await txs.getDetail(id);
    expect(d.splits.length, 2);
    expect(await balance(a), 9000);
  });

  test('delete then restore (undo) round-trips tags and splits', () async {
    final a = await acct('A', opening: 10000);
    final id = await txs.add(
      input(
        'expense',
        1000,
        a,
        tags: ['trip', 'work'],
        splits: [SplitInput(expenseCat, 400), SplitInput(expenseCat2, 600)],
      ),
    );
    final snap = await txs.delete(id);
    expect(await balance(a), 10000);
    expect(await db.select(db.transactionSplits).get(), isEmpty);
    await txs.restore(snap);
    expect(await balance(a), 9000);
    final d = await txs.getDetail(id);
    expect(d.tagNames.toSet(), {'trip', 'work'});
    expect(d.splits.length, 2);
  });

  test('update replaces amount and tags', () async {
    final a = await acct('A', opening: 10000);
    final id = await txs.add(input('expense', 1000, a, tags: ['x']));
    await txs.update(id, input('expense', 2000, a, tags: ['y']));
    final d = await txs.getDetail(id);
    expect(d.tx.amountMinor, 2000);
    expect(d.tagNames, ['y']);
    expect(await balance(a), 8000);
  });

  test(
    'edit, delete and undo of a transfer keep every balance exact',
    () async {
      final a = await acct('A', opening: 10000);
      final b = await acct('B', opening: 500);
      final c = await acct('C');
      final id = await txs.add(input('transfer', 3000, a, to: b));
      expect([await balance(a), await balance(b)], [7000, 3500]);

      // Re-point the transfer at another account and amount.
      await txs.update(id, input('transfer', 1200, a, to: c));
      expect(
        [await balance(a), await balance(b), await balance(c)],
        [8800, 500, 1200],
      );

      final snap = await txs.delete(id);
      expect(
        [await balance(a), await balance(b), await balance(c)],
        [10000, 500, 0],
      );
      await txs.restore(snap);
      expect(
        [await balance(a), await balance(b), await balance(c)],
        [8800, 500, 1200],
      );
    },
  );

  test('cross-currency transfer edit and delete are exact', () async {
    final lkr = await acct('LKR', opening: 100000);
    final usd = await acct('USD', c: Currency.usd);
    final id = await txs.add(
      input('transfer', 30000, lkr, to: usd, toAmount: 100),
    );
    expect([await balance(lkr), await balance(usd)], [70000, 100]);
    await txs.update(id, input('transfer', 60000, lkr, to: usd, toAmount: 190));
    expect([await balance(lkr), await balance(usd)], [40000, 190]);
    await txs.delete(id);
    expect([await balance(lkr), await balance(usd)], [100000, 0]);
  });

  test('a rejected edit leaves the original transaction untouched', () async {
    final a = await acct('A', opening: 10000);
    final id = await txs.add(input('expense', 1000, a, tags: ['keep']));
    await expectLater(
      txs.update(id, input('expense', 0, a)), // invalid amount
      throwsA(isA<FinanceException>()),
    );
    final d = await txs.getDetail(id);
    expect(d.tx.amountMinor, 1000);
    expect(d.tagNames, ['keep']);
    expect(await balance(a), 9000);
  });

  test('an edit that splits an expense preserves the total effect', () async {
    final a = await acct('A', opening: 10000);
    final id = await txs.add(input('expense', 900, a));
    await txs.update(
      id,
      input(
        'expense',
        900,
        a,
        splits: [SplitInput(expenseCat2, 400), SplitInput(expenseCat, 500)],
      ),
    );
    expect(await balance(a), 9100);
    expect((await txs.getDetail(id)).splits.length, 2);
    await txs.update(id, input('expense', 900, a)); // back to a single line
    expect((await txs.getDetail(id)).splits, isEmpty);
    expect(await balance(a), 9100);
  });

  test('deleting a missing transaction reports a clear error', () async {
    expect(() => txs.delete('nope'), throwsA(isA<FinanceException>()));
  });

  test('filters', () async {
    final a = await acct('A', opening: 100000);
    final b = await acct('B');
    await txs.add(
      input(
        'expense',
        1000,
        a,
        merchant: 'Keells',
        tags: ['food'],
        at: DateTime(2026, 1, 5),
      ),
    );
    await txs.add(input('income', 5000, a, at: DateTime(2026, 2, 5)));
    await txs.add(input('transfer', 700, a, to: b, at: DateTime(2026, 3, 5)));
    await txs.add(
      input(
        'expense',
        900,
        a,
        splits: [SplitInput(expenseCat2, 400), SplitInput(expenseCat, 500)],
        at: DateTime(2026, 4, 5),
      ),
    );

    Future<int> count(TransactionFilter f) async =>
        (await txs.watch(f).first).length;

    expect(await count(const TransactionFilter()), 4);
    expect(await count(const TransactionFilter(query: 'keel')), 1);
    expect(await count(const TransactionFilter(types: {'income'})), 1);
    expect(await count(TransactionFilter(accountIds: {b})), 1);
    expect(await count(TransactionFilter(categoryIds: {expenseCat2})), 1);
    expect(
      await count(const TransactionFilter(minMinor: 900, maxMinor: 1000)),
      2,
    );
    expect(
      await count(
        TransactionFilter(
          from: DateTime(2026, 2, 1),
          to: DateTime(2026, 3, 31),
        ),
      ),
      2,
    );
    final tag = (await db.select(db.tags).get()).single.id;
    expect(await count(TransactionFilter(tagIds: {tag})), 1);
    expect(
      (await txs.watch(const TransactionFilter(), limit: 2).first).length,
      2,
    );
  });

  test(
    'opening balance adjustment is audited; archive keeps history',
    () async {
      final a = await acct('A', opening: 1000);
      await txs.add(input('expense', 100, a));
      await accounts.adjustOpeningBalance(a, 2000);
      expect(await balance(a), 1900);
      final logs = await db.select(db.auditLogs).get();
      expect(logs.any((l) => l.action == 'adjust_opening_balance'), isTrue);
      await accounts.setArchived(a, true);
      expect(await accounts.watchAll().first, isEmpty);
      expect(await balance(a), 1900);
      expect(
        () => txs.add(input('expense', 100, a)),
        throwsA(isA<FinanceException>()),
      );
    },
  );

  test('default categories are seeded once', () async {
    final n = (await db.select(db.categories).get()).length;
    await db.seedDefaultCategories();
    expect((await db.select(db.categories).get()).length, n);
  });
}
