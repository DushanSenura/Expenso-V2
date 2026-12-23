import 'dart:math';

import 'package:drift/drift.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';

/// Builds a large, entirely fictional ledger for scale tests. Deterministic
/// (seeded), so runs are comparable. Nothing here resembles real data.
class Dataset {
  Dataset(this.db, this.accountIds, this.categoryIds, this.rows);
  final AppDatabase db;
  final List<String> accountIds;
  final List<String> categoryIds;
  final int rows;

  /// [rows] transactions spread over [years] years ending now: ~85% expenses,
  /// ~10% income, ~5% transfers, 200 merchants, 5 accounts, 1 in 6 tagged
  /// (30 tags), 1 in 20 split in two.
  static Future<Dataset> build(
    AppDatabase db,
    int rows, {
    int years = 8,
    int seed = 7,
  }) async {
    await db.seedDefaultCategories();
    final accounts = AccountRepository(db);
    final ids = <String>[
      for (var i = 0; i < 5; i++)
        await accounts.create(
          name: 'Account $i',
          type: i == 4 ? 'savings' : 'bank',
          currency: Currency.lkr,
          openingBalanceMinor: 5000000,
        ),
    ];
    final cats = (await db.select(db.categories).get())
        .where((c) => c.kind == 'expense')
        .map((c) => c.id)
        .toList();
    final incomeCat = (await db.select(db.categories).get())
        .firstWhere((c) => c.kind == 'income')
        .id;
    final rnd = Random(seed);
    final now = DateTime.now();
    final span = Duration(days: 365 * years).inMinutes;
    final created = DateTime(2018);
    DateTime when(int i) =>
        now.subtract(Duration(minutes: (i * span ~/ rows) + rnd.nextInt(60)));

    final tagIds = [for (var i = 0; i < 30; i++) 'dt$i'];
    final txs = <TransactionsCompanion>[];
    final splits = <TransactionSplitsCompanion>[];
    final txTags = <TransactionTagsCompanion>[];
    for (var i = 0; i < rows; i++) {
      final kind = i % 20 == 0 ? 2 : (i % 10 == 0 ? 1 : 0);
      final acct = ids[rnd.nextInt(ids.length)];
      final amount = 500 + rnd.nextInt(2500000);
      final id = 'd$i';
      txs.add(
        TransactionsCompanion.insert(
          id: id,
          type: const ['expense', 'income', 'transfer'][kind],
          amountMinor: amount,
          currencyCode: 'LKR',
          accountId: acct,
          toAccountId: Value(
            kind == 2 ? ids[(ids.indexOf(acct) + 1) % ids.length] : null,
          ),
          categoryId: Value(
            kind == 0
                ? cats[rnd.nextInt(cats.length)]
                : (kind == 1 ? incomeCat : null),
          ),
          merchant: Value(kind == 0 ? 'Merchant ${rnd.nextInt(200)}' : null),
          occurredAt: when(i),
          createdAt: created,
          updatedAt: created,
        ),
      );
      if (kind == 0 && i % 20 == 3) {
        // Two parts that add up exactly to the total.
        for (var k = 0; k < 2; k++) {
          splits.add(
            TransactionSplitsCompanion.insert(
              id: 'ds$i-$k',
              transactionId: id,
              categoryId: cats[k],
              amountMinor: k == 0 ? amount ~/ 2 : amount - amount ~/ 2,
            ),
          );
        }
      }
      if (i % 6 == 0) {
        txTags.add(
          TransactionTagsCompanion.insert(
            transactionId: id,
            tagId: tagIds[i % 30],
          ),
        );
      }
    }
    await db.batch((b) {
      b.insertAll(db.tags, [
        for (final t in tagIds) TagsCompanion.insert(id: t, name: t),
      ]);
      b.insertAll(db.transactions, txs);
      b.insertAll(db.transactionSplits, splits);
      b.insertAll(db.transactionTags, txTags);
    });
    await db.backfillMerchants();
    return Dataset(db, ids, cats, rows);
  }
}
