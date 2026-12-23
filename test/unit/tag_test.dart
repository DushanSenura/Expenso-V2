import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/errors/finance_exception.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/tags/data/tag_repository.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late TagRepository tags;
  late TransactionRepository txs;
  late AccountRepository accounts;
  late String acct, cat;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.seedDefaultCategories();
    tags = TagRepository(db);
    txs = TransactionRepository(db);
    accounts = AccountRepository(db);
    acct = await accounts.create(
      name: 'Main',
      type: 'bank',
      currency: Currency.lkr,
      openingBalanceMinor: 100000,
    );
    cat = (await db.select(db.categories).get())
        .firstWhere((c) => c.kind == 'expense')
        .id;
  });
  tearDown(() => db.close());

  Future<String> spend(int amount, List<String> tagNames, {DateTime? at}) =>
      txs.add(
        TransactionInput(
          type: 'expense',
          amountMinor: amount,
          currencyCode: 'LKR',
          accountId: acct,
          categoryId: cat,
          occurredAt: at ?? DateTime(2026, 3, 10),
          tags: tagNames,
        ),
      );

  Future<List<TagSummary>> dir({bool archived = false, String q = ''}) =>
      tags.watchDirectory(includeArchived: archived, query: q).first;

  Future<int> balance() async =>
      (await accounts.watchAll().first).single.balanceMinor;

  test(
    'create validates, rejects duplicates case-insensitively, stores colour',
    () async {
      final id = await tags.create('  Holiday ', color: tagPalette[2]);
      final t = (await dir()).single.tag;
      expect(t.id, id);
      expect(t.name, 'Holiday');
      expect(tagColorOf(t), tagPalette[2]);
      await expectLater(
        tags.create('holiday'),
        throwsA(isA<FinanceException>()),
      );
      await expectLater(tags.create('   '), throwsA(isA<FinanceException>()));
    },
  );

  test('a tag without a colour gets a stable default', () async {
    await spend(100, ['food']);
    final t = (await dir()).single.tag;
    expect(t.colorValue, isNull);
    expect(tagColorOf(t), tagColorOf(t));
    expect(tagPalette, contains(tagColorOf(t)));
  });

  test('counts, last use and search', () async {
    await spend(100, ['food', 'weekend'], at: DateTime(2026, 1, 1));
    await spend(100, ['food'], at: DateTime(2026, 2, 1));
    await tags.create('unused');
    final byName = {for (final s in await dir()) s.tag.name: s};
    expect(byName['food']!.transactionCount, 2);
    expect(byName['food']!.lastAt, DateTime(2026, 2, 1));
    expect(byName['weekend']!.transactionCount, 1);
    expect(byName['unused']!.transactionCount, 0);
    expect(byName['unused']!.lastAt, isNull);
    expect((await dir(q: 'WEEK')).map((s) => s.tag.name), ['weekend']);
  });

  test('rename and recolour keep every transaction tagged', () async {
    final id = await spend(100, ['fod']);
    final tagId = (await dir()).single.tag.id;
    await tags.update(tagId, name: 'Food', color: tagPalette[4]);
    final d = await txs.getDetail(id);
    expect(d.tagNames, ['Food']);
    expect(tagColorOf((await dir()).single.tag), tagPalette[4]);
    await tags.create('Other');
    await expectLater(
      tags.update(tagId, name: 'other'),
      throwsA(isA<FinanceException>()),
    );
    expect((await txs.getDetail(id)).tagNames, ['Food']);
  });

  test(
    'merge moves transactions, avoids duplicate links and keeps money exact',
    () async {
      final a = await spend(100, ['fod', 'food']); // carries both
      final b = await spend(200, ['fod']);
      final c = await spend(300, ['food']);
      final before = await balance();
      final all = {for (final s in await dir()) s.tag.name: s.tag.id};
      final moved = await tags.merge(all['fod']!, all['food']!);
      expect(moved, 2);
      expect((await dir()).map((s) => s.tag.name), ['food']);
      expect((await txs.getDetail(a)).tagNames, ['food']);
      expect((await txs.getDetail(b)).tagNames, ['food']);
      expect((await txs.getDetail(c)).tagNames, ['food']);
      expect((await dir()).single.transactionCount, 3);
      expect(await balance(), before);
      expect((await db.select(db.transactions).get()).length, 3);
      final audit = (await db.select(db.auditLogs).get()).map((l) => l.action);
      expect(audit, contains('merge'));
    },
  );

  test(
    'merge rejects itself and unknown tags without changing anything',
    () async {
      await spend(100, ['food']);
      final id = (await dir()).single.tag.id;
      await expectLater(tags.merge(id, id), throwsA(isA<FinanceException>()));
      await expectLater(tags.merge(id, 'missing'), throwsA(anything));
      expect((await dir()).single.transactionCount, 1); // rolled back
    },
  );

  test(
    'delete detaches the tag but never touches transactions or balances',
    () async {
      final id = await spend(500, ['food']);
      final before = await balance();
      final detached = await tags.delete((await dir()).single.tag.id);
      expect(detached, 1);
      expect(await dir(), isEmpty);
      expect((await txs.getDetail(id)).tagNames, isEmpty);
      expect((await txs.getDetail(id)).tx.amountMinor, 500);
      expect(await balance(), before);
      expect(await db.select(db.transactionTags).get(), isEmpty);
    },
  );

  test(
    'archive hides the tag from suggestions but keeps it on history; reuse restores it',
    () async {
      final id = await spend(100, ['food']);
      final tagId = (await dir()).single.tag.id;
      await tags.setArchived(tagId, true);
      expect(await dir(), isEmpty);
      expect((await dir(archived: true)).single.tag.isArchived, isTrue);
      expect((await txs.getDetail(id)).tagNames, ['food']);
      await spend(100, ['FOOD']);
      expect((await dir()).single.tag.isArchived, isFalse);
      expect((await dir()).single.transactionCount, 2);
    },
  );

  test('filter by several tags: any vs all', () async {
    await spend(100, ['a']);
    await spend(100, ['b']);
    await spend(100, ['a', 'b']);
    await spend(100, []);
    final ids = {for (final s in await dir()) s.tag.name: s.tag.id};
    Future<int> count(Set<String> t, {required bool all}) async =>
        (await txs.watch(TransactionFilter(tagIds: t, tagMatchAll: all)).first)
            .length;
    expect(await count({ids['a']!}, all: false), 2);
    expect(await count({ids['a']!, ids['b']!}, all: false), 3);
    expect(await count({ids['a']!, ids['b']!}, all: true), 1);
    expect(await count({}, all: true), 4);
    expect(
      await txs
          .fetchAll(
            TransactionFilter(
              tagIds: {ids['a']!, ids['b']!},
              tagMatchAll: true,
            ),
          )
          .then((l) => l.length),
      1,
    );
  });

  test('copyWith keeps the match mode and tags', () {
    const f = TransactionFilter(tagIds: {'x', 'y'}, tagMatchAll: true);
    expect(f.copyWith(query: 'q').tagMatchAll, isTrue);
    expect(f.copyWith(tagMatchAll: false).tagMatchAll, isFalse);
  });

  test('editing a transaction re-links tags without losing others', () async {
    final id = await spend(100, ['a', 'b']);
    await txs.update(
      id,
      TransactionInput(
        type: 'expense',
        amountMinor: 100,
        currencyCode: 'LKR',
        accountId: acct,
        categoryId: cat,
        occurredAt: DateTime(2026, 3, 10),
        tags: const ['b', 'c'],
      ),
    );
    expect((await txs.getDetail(id)).tagNames.toSet(), {'b', 'c'});
    final byName = {for (final s in await dir()) s.tag.name: s};
    expect(byName['a']!.transactionCount, 0);
    expect(byName['b']!.transactionCount, 1);
  });
}
