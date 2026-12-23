import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/errors/finance_exception.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/merchants/data/merchant_repository.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late MerchantRepository merchants;
  late TransactionRepository txs;
  late String lkr, usd, food, transport, salary;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.seedDefaultCategories();
    merchants = MerchantRepository(db);
    txs = TransactionRepository(db);
    final accounts = AccountRepository(db);
    lkr = await accounts.create(
      name: 'Main',
      type: 'bank',
      currency: Currency.lkr,
      openingBalanceMinor: 1000000,
    );
    usd = await accounts.create(
      name: 'USD',
      type: 'cash',
      currency: Currency.usd,
      openingBalanceMinor: 100000,
    );
    final cats = await db.select(db.categories).get();
    food = cats.firstWhere((c) => c.name == 'Food & Dining').id;
    transport = cats.firstWhere((c) => c.kind == 'expense' && c.id != food).id;
    salary = cats.firstWhere((c) => c.kind == 'income').id;
  });
  tearDown(() => db.close());

  Future<String> spend(
    String? merchant,
    int amount, {
    String? account,
    String currency = 'LKR',
    String type = 'expense',
    DateTime? at,
  }) => txs.add(
    TransactionInput(
      type: type,
      amountMinor: amount,
      currencyCode: currency,
      accountId: account ?? lkr,
      categoryId: type == 'income' ? salary : food,
      merchant: merchant,
      occurredAt: at ?? DateTime(2026, 3, 10),
    ),
  );

  Future<List<MerchantSummary>> dir({bool archived = false, String q = ''}) =>
      merchants.watchDirectory(includeArchived: archived, query: q).first;

  test(
    'using a new merchant name registers it once, in one spelling',
    () async {
      await spend('Keells', 1000);
      await spend('  keells ', 500);
      await spend('KEELLS', 700);
      final list = await dir();
      expect(list.length, 1);
      expect(list.single.merchant.name, 'Keells');
      // Stored transactions use the directory spelling.
      final names = (await db.select(db.transactions).get()).map(
        (t) => t.merchant,
      );
      expect(names.toSet(), {'Keells'});
      expect(list.single.transactionCount, 3);
      expect(list.single.spentIn('LKR'), 2200);
    },
  );

  test('transfers and blank names create no merchant', () async {
    final to = await AccountRepository(db).create(
      name: 'Savings',
      type: 'bank',
      currency: Currency.lkr,
      openingBalanceMinor: 0,
    );
    await txs.add(
      TransactionInput(
        type: 'transfer',
        amountMinor: 100,
        currencyCode: 'LKR',
        accountId: lkr,
        toAccountId: to,
        merchant: 'Ignored',
        occurredAt: DateTime(2026, 3, 1),
      ),
    );
    await spend('   ', 100);
    expect(await dir(), isEmpty);
  });

  test(
    'manual add validates and rejects duplicates case-insensitively',
    () async {
      await merchants.create('Cargills');
      await expectLater(
        merchants.create('cargills'),
        throwsA(isA<FinanceException>()),
      );
      await expectLater(
        merchants.create('  '),
        throwsA(isA<FinanceException>()),
      );
      await expectLater(
        merchants.create('X', defaultCategoryId: 'missing'),
        throwsA(isA<FinanceException>()),
      );
      expect((await dir()).length, 1);
    },
  );

  test('stats: spending is per currency, income is not spending', () async {
    await spend('Uber', 2000, at: DateTime(2026, 1, 5));
    await spend('Uber', 3000, at: DateTime(2026, 2, 5));
    await spend(
      'Uber',
      10,
      account: usd,
      currency: 'USD',
      at: DateTime(2026, 2, 9),
    );
    await spend('Uber', 999, type: 'income', at: DateTime(2026, 2, 20));
    final s = (await dir()).single;
    expect(s.transactionCount, 4);
    expect(s.spentByCurrency, {'LKR': 5000, 'USD': 10});
    expect(s.lastAt, DateTime(2026, 2, 20));
  });

  test('a merchant with no transactions has empty stats', () async {
    await merchants.create('Quiet');
    final s = (await dir()).single;
    expect(s.transactionCount, 0);
    expect(s.lastAt, isNull);
    expect(s.spentByCurrency, isEmpty);
  });

  test('search matches names case-insensitively', () async {
    await merchants.create('Keells');
    await merchants.create('Cargills');
    expect((await dir(q: 'KEE')).map((s) => s.merchant.name), ['Keells']);
    expect(await dir(q: 'zzz'), isEmpty);
  });

  test('rename rewrites history atomically and refuses collisions', () async {
    final id = await merchants.create('Keels');
    await spend('keels', 1000);
    await db
        .into(db.transactionTemplates)
        .insert(
          TransactionTemplatesCompanion.insert(
            id: 't1',
            name: 'Groceries',
            type: 'expense',
            amountMinor: const Value(100),
            currencyCode: 'LKR',
            merchant: const Value('Keels'),
            createdAt: DateTime(2026, 1, 1),
          ),
        );
    await merchants.create('Cargills');
    await expectLater(
      merchants.update(id, name: 'cargills'),
      throwsA(isA<FinanceException>()),
    );
    expect((await db.select(db.transactions).get()).single.merchant, 'Keels');

    await merchants.update(id, name: 'Keells');
    expect((await db.select(db.transactions).get()).single.merchant, 'Keells');
    expect(
      (await db.select(db.transactionTemplates).get()).single.merchant,
      'Keells',
    );
    expect(
      (await dir()).firstWhere((s) => s.merchant.id == id).transactionCount,
      1,
    );
    expect(
      (await db.select(db.auditLogs).get()).any((l) => l.action == 'rename'),
      isTrue,
    );
  });

  test(
    'delete only when unused; otherwise archive keeps history intact',
    () async {
      final unused = await merchants.create('Unused');
      await merchants.delete(unused);
      expect(await dir(), isEmpty);

      await spend('Keells', 1000);
      final id = (await dir()).single.merchant.id;
      await expectLater(merchants.delete(id), throwsA(isA<FinanceException>()));
      expect(
        (await db.select(db.transactions).get()).single.merchant,
        'Keells',
      );

      await merchants.setArchived(id, true);
      expect(await dir(), isEmpty);
      final all = await dir(archived: true);
      expect(all.single.merchant.isArchived, isTrue);
      expect(all.single.transactionCount, 1);
      expect(await txs.recentMerchants(), isEmpty); // hidden from suggestions

      // Using it again brings it back.
      await spend('keells', 100);
      expect((await dir()).single.merchant.isArchived, isFalse);
    },
  );

  test('filter by one or several merchants, case-insensitively', () async {
    await spend('Keells', 100);
    await spend('Uber', 200);
    await spend('Cargills', 300);
    await spend(null, 400);
    Future<int> count(Set<String> m) async =>
        (await txs.watch(TransactionFilter(merchants: m)).first).length;
    expect(await count({'keells'}), 1);
    expect(await count({'Keells', 'UBER'}), 2);
    expect(await count({'nobody'}), 0);
    expect(await count({}), 4);
    expect(const TransactionFilter(merchants: {'a'}).isEmpty, isFalse);
  });

  test('default category is stored and offered for prefilling', () async {
    final id = await merchants.create('Pickme', defaultCategoryId: transport);
    expect(await merchants.defaultCategories(), {'pickme': transport});
    await merchants.update(id, name: 'Pickme', defaultCategoryId: null);
    expect(await merchants.defaultCategories(), isEmpty);
  });

  test('monthly spend covers the window in one currency', () async {
    await spend('Uber', 100, at: DateTime(2026, 6, 3));
    await spend('Uber', 50, at: DateTime(2026, 6, 20));
    await spend('Uber', 25, at: DateTime(2026, 4, 1));
    await spend(
      'Uber',
      9,
      account: usd,
      currency: 'USD',
      at: DateTime(2026, 6, 3),
    );
    final m = await merchants.monthlySpend(
      'uber',
      'LKR',
      now: DateTime(2026, 6, 30),
    );
    expect(m.length, 6);
    expect(m.first.month, DateTime(2026, 1));
    expect(m.last.spentMinor, 150);
    expect(m.firstWhere((x) => x.month.month == 4).spentMinor, 25);
  });

  test('backfill builds the directory from existing history, once', () async {
    await db.customStatement('DELETE FROM merchants');
    await spend('Keells', 100);
    await db.customStatement('DELETE FROM merchants');
    await db.customStatement("UPDATE transactions SET merchant = 'keells'");
    await spend(null, 1);
    await db.backfillMerchants();
    await db.backfillMerchants();
    expect((await db.select(db.merchants).get()).map((m) => m.name), [
      'keells',
    ]);
  });

  test(
    'editing a transaction to another merchant moves its statistics',
    () async {
      final id = await spend('Keells', 1000);
      await txs.update(
        id,
        TransactionInput(
          type: 'expense',
          amountMinor: 1000,
          currencyCode: 'LKR',
          accountId: lkr,
          categoryId: food,
          merchant: 'Cargills',
          occurredAt: DateTime(2026, 3, 10),
        ),
      );
      final byName = {for (final s in await dir()) s.merchant.name: s};
      expect(byName['Keells']!.transactionCount, 0);
      expect(byName['Cargills']!.transactionCount, 1);
    },
  );
}
