import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/errors/finance_exception.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/backup/data/backup_service.dart';
import 'package:expenso_v2/features/budgets/data/budget_repository.dart';
import 'package:expenso_v2/features/budgets/domain/budget_calculations.dart';
import 'package:expenso_v2/features/categories/data/category_repository.dart';
import 'package:expenso_v2/features/categories/domain/category_tree.dart';
import 'package:expenso_v2/features/dashboard/domain/dashboard_calculations.dart';
import 'package:expenso_v2/features/export/domain/csv_export.dart';
import 'package:expenso_v2/core/services/receipt_store.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;
  late CategoryRepository cats;
  late TransactionRepository txs;
  late String acct;
  late String food, groceries, restaurants, fuel, salary;

  Future<String> add(String name, {String kind = 'expense', String? parent}) =>
      cats.add(
        name: name,
        kind: kind,
        color: 0xFF22C55E,
        iconKey: 'other',
        parentId: parent,
      );

  Future<void> spend(
    String? category,
    int minor, {
    List<SplitInput> splits = const [],
    String currency = 'LKR',
    String? account,
    int day = 5,
  }) async {
    await txs.add(
      TransactionInput(
        type: 'expense',
        amountMinor: minor,
        currencyCode: currency,
        accountId: account ?? acct,
        categoryId: splits.isEmpty ? category : null,
        splits: splits,
        occurredAt: DateTime(2026, 3, day),
      ),
    );
  }

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.seedDefaultCategories();
    cats = CategoryRepository(db);
    txs = TransactionRepository(db);
    acct = await AccountRepository(db).create(
      name: 'Main',
      type: 'bank',
      currency: Currency.lkr,
      openingBalanceMinor: 10000000,
    );
    food = await add('Groceries & Food');
    groceries = await add('Groceries', parent: food);
    restaurants = await add('Restaurants', parent: food);
    fuel = await add('Fuel');
    salary = await add('Pay', kind: 'income');
  });
  tearDown(() => db.close());

  group('rules', () {
    test('a subcategory needs a top-level parent of the same kind', () async {
      // Third level is refused.
      await expectLater(
        add('Organic', parent: groceries),
        throwsA(isA<FinanceException>()),
      );
      // Income parent for an expense subcategory is refused.
      await expectLater(
        add('Bonus', kind: 'expense', parent: salary),
        throwsA(isA<FinanceException>()),
      );
      // Missing parent is refused.
      await expectLater(
        add('Ghost', parent: 'nope'),
        throwsA(isA<FinanceException>()),
      );
    });

    test('names are unique per parent, not globally', () async {
      await expectLater(
        add('groceries', parent: food),
        throwsA(isA<FinanceException>()),
      );
      // Same name under a different parent is fine.
      await add('Groceries', parent: fuel);
    });

    test('cycles are impossible: parents cannot become children', () async {
      await expectLater(
        cats.update(
          food,
          name: 'Groceries & Food',
          color: 1,
          iconKey: 'x',
          parentId: fuel,
          changeParent: true,
        ),
        throwsA(isA<FinanceException>()),
      );
      await expectLater(
        cats.update(
          fuel,
          name: 'Fuel',
          color: 1,
          iconKey: 'x',
          parentId: fuel,
          changeParent: true,
        ),
        throwsA(isA<FinanceException>()),
      );
      await expectLater(
        cats.update(
          fuel,
          name: 'Fuel',
          color: 1,
          iconKey: 'x',
          parentId: groceries, // depth 3
          changeParent: true,
        ),
        throwsA(isA<FinanceException>()),
      );
    });

    test('a category can be moved under a parent and back out', () async {
      await cats.update(
        fuel,
        name: 'Fuel',
        color: 1,
        iconKey: 'x',
        parentId: food,
        changeParent: true,
      );
      var all = await cats.watchAll(includeArchived: true).first;
      expect(all.firstWhere((c) => c.id == fuel).parentId, food);
      await cats.update(
        fuel,
        name: 'Fuel',
        color: 1,
        iconKey: 'x',
        parentId: null,
        changeParent: true,
      );
      all = await cats.watchAll(includeArchived: true).first;
      expect(all.firstWhere((c) => c.id == fuel).parentId, isNull);
    });

    test('rename without changeParent keeps the parent', () async {
      await cats.update(groceries, name: 'Supermarket', color: 1, iconKey: 'x');
      final all = await cats.watchAll(includeArchived: true).first;
      expect(all.firstWhere((c) => c.id == groceries).parentId, food);
    });

    test('archiving a parent archives its subcategories', () async {
      await cats.setArchived(food, true);
      final all = await cats.watchAll(includeArchived: true).first;
      expect(all.firstWhere((c) => c.id == groceries).isArchived, isTrue);
      expect(all.firstWhere((c) => c.id == restaurants).isArchived, isTrue);
      // A subcategory cannot be restored under an archived parent.
      await expectLater(
        cats.setArchived(groceries, false),
        throwsA(isA<FinanceException>()),
      );
      await cats.setArchived(food, false);
      await cats.setArchived(groceries, false);
    });

    test('delete: unused categories go, used ones must be archived', () async {
      final spare = await add('Spare', parent: fuel);
      await cats.delete(spare);
      await spend(groceries, 1000);
      expect(await cats.usageCount(groceries), 1);
      await expectLater(
        cats.delete(groceries),
        throwsA(isA<FinanceException>()),
      );
      // A parent with subcategories is "in use" too.
      await expectLater(cats.delete(food), throwsA(isA<FinanceException>()));
      // History is untouched.
      expect((await txs.fetchAll(const TransactionFilter())).length, 1);
    });

    test('usage counts include split parts', () async {
      await spend(
        null,
        3000,
        splits: [SplitInput(groceries, 1000), SplitInput(fuel, 2000)],
      );
      await spend(groceries, 500);
      expect(await cats.transactionCount(groceries), 2);
      expect(await cats.transactionCount(fuel), 1);
    });
  });

  group('tree', () {
    test('ordering, labels, roll-up map', () async {
      final tree = CategoryTree(
        await cats.watchAll(includeArchived: true).first,
      );
      expect(tree.label(groceries), 'Groceries & Food › Groceries');
      expect(tree.label(fuel), 'Fuel');
      expect(tree.rootOf(restaurants), food);
      expect(tree.rootOf(food), food);
      expect(tree.idsUnder(food), {food, groceries, restaurants});
      expect(tree.parentOf, {groceries: food, restaurants: food});
      final names = tree.ordered(kind: 'expense').map((c) => c.name).toList();
      final i = names.indexOf('Groceries & Food');
      expect(names.sublist(i, i + 3), [
        'Groceries & Food',
        'Groceries',
        'Restaurants',
      ]);
    });

    test('archived parents hide their subcategories in pickers', () async {
      await cats.setArchived(food, true);
      final tree = CategoryTree(
        await cats.watchAll(includeArchived: true).first,
      );
      final ids = tree.ordered(kind: 'expense').map((c) => c.id);
      expect(ids, isNot(contains(groceries)));
      expect(ids, isNot(contains(restaurants)));
      expect(ids, isNot(contains(food)));
    });
  });

  group('aggregation never double-counts', () {
    test('spendingByCategory rolls up and totals stay equal', () async {
      await spend(food, 1000); // directly on the parent
      await spend(groceries, 2000);
      await spend(restaurants, 3000);
      await spend(
        null,
        5000,
        splits: [SplitInput(groceries, 2000), SplitInput(fuel, 3000)],
      );
      final all = await db.select(db.transactions).get();
      final splits = await db.select(db.transactionSplits).get();
      final tree = CategoryTree(
        await cats.watchAll(includeArchived: true).first,
      );

      final detail = spendingByCategory(all, splits);
      final rolled = spendingByCategory(all, splits, parentOf: tree.parentOf);
      int sum(List<CategorySlice> l) => l.fold(0, (a, s) => a + s.amountMinor);
      expect(sum(detail), 11000);
      expect(sum(rolled), 11000, reason: 'roll-up must not change the total');
      final byId = {for (final s in rolled) s.categoryId: s.amountMinor};
      expect(byId[food], 1000 + 2000 + 3000 + 2000);
      expect(byId[fuel], 3000);
      expect(byId.containsKey(groceries), isFalse);
      final d = {for (final s in detail) s.categoryId: s.amountMinor};
      expect(d[groceries], 4000);
      expect(d[food], 1000);
    });

    test(
      'a parent budget counts subcategories; a child budget only itself',
      () async {
        final budgets = BudgetRepository(db);
        final parentBudget = await budgets.create(
          name: 'Food',
          limitMinor: 100000,
          currencyCode: 'LKR',
          period: BudgetPeriod.monthly,
          categoryId: food,
        );
        final childBudget = await budgets.create(
          name: 'Groceries only',
          limitMinor: 100000,
          currencyCode: 'LKR',
          period: BudgetPeriod.monthly,
          categoryId: groceries,
        );
        await spend(food, 1000);
        await spend(groceries, 2000);
        await spend(restaurants, 3000);
        await spend(
          null,
          6000,
          splits: [SplitInput(groceries, 4000), SplitInput(fuel, 2000)],
        );
        final usd = await AccountRepository(db).create(
          name: 'USD',
          type: 'bank',
          currency: Currency.usd,
          openingBalanceMinor: 10000000,
        );
        await spend(
          groceries,
          9999,
          currency: 'USD',
          account: usd,
        ); // other currency
        await spend(fuel, 7000); // unrelated
        final plans = await db.select(db.budgetPlans).get();
        final win = monthWindow(DateTime(2026, 3, 15));
        final p = plans.firstWhere((x) => x.id == parentBudget);
        final c = plans.firstWhere((x) => x.id == childBudget);
        expect(await budgets.spentIn(p, win), 1000 + 2000 + 3000 + 4000);
        expect(await budgets.spentIn(c, win), 2000 + 4000);
      },
    );

    test('filtering by a parent includes subcategory transactions', () async {
      await spend(food, 100);
      await spend(groceries, 200);
      await spend(
        null,
        900,
        splits: [SplitInput(restaurants, 400), SplitInput(fuel, 500)],
      );
      await spend(fuel, 300);
      Future<int> count(Set<String> ids) async =>
          (await txs.fetchAll(TransactionFilter(categoryIds: ids))).length;
      expect(await count({food}), 3); // parent + child + split with a child
      expect(await count({groceries}), 1);
      expect(await count({fuel}), 2);
      expect(await count({groceries, fuel}), 3);
    });
  });

  group('export and backup', () {
    test('CSV carries the "Parent › Child" label', () async {
      await spend(groceries, 1500);
      final rows = await txs.fetchAll(const TransactionFilter());
      final tree = CategoryTree(
        await cats.watchAll(includeArchived: true).first,
      );
      final csv = utf8.decode(
        buildTransactionsCsv(
          rows: rows,
          accountNames: {acct: 'Main'},
          accountCurrencies: {acct: 'LKR'},
          categoryNames: {
            for (final id in [groceries, food]) id: tree.label(id),
          },
        ),
      );
      expect(csv, contains('Groceries & Food › Groceries'));
    });

    Future<(BackupService, Directory)> backupService() async {
      final dir = await Directory.systemTemp.createTemp('expenso_sub_');
      addTearDown(() => dir.delete(recursive: true));
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      return (
        BackupService(
          db,
          DirectoryReceiptStore(Directory('${dir.path}/r')),
          prefs,
          kdfIterations: 1000,
        ),
        dir,
      );
    }

    test('backup and restore keep the hierarchy', () async {
      final (backup, _) = await backupService();
      await spend(groceries, 1500);
      final bytes = await backup.createBackup();
      await db.customStatement('UPDATE categories SET parent_id = NULL');
      await backup.restore(await backup.inspect(bytes));
      final all = await cats.watchAll(includeArchived: true).first;
      expect(all.firstWhere((c) => c.id == groceries).parentId, food);
      expect(
        (await db.customSelect('PRAGMA foreign_key_check').get()),
        isEmpty,
      );
    });

    test('a pre-subcategory (v9) backup restores as a flat list', () async {
      final (backup, _) = await backupService();
      await spend(fuel, 1500);
      final doc =
          jsonDecode(utf8.decode(await backup.createBackup()))
              as Map<String, dynamic>;
      doc['schemaVersion'] = 9;
      for (final r in (doc['tables']['categories'] as List)) {
        (r as Map).remove('parent_id');
      }
      final old = Uint8List.fromList(utf8.encode(jsonEncode(doc)));
      await backup.restore(await backup.inspect(old));
      final all = await cats.watchAll(includeArchived: true).first;
      expect(all.where((c) => c.parentId != null), isEmpty);
      expect((await txs.fetchAll(const TransactionFilter())).length, 1);
    });
  });
}
