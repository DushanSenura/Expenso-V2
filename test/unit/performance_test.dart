import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/dashboard/data/dashboard_repository.dart';
import 'package:expenso_v2/features/dashboard/domain/dashboard_calculations.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

/// Guards the hot paths against accidental slowdowns with a realistic large
/// data set (about 8 years of heavy use). Limits are deliberately generous so
/// the test is stable on slow machines; a missing index would blow far past
/// them.
void main() {
  const rows = 20000;
  late AppDatabase db;
  late String firstAccount;
  final now = DateTime.now();

  setUpAll(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.seedDefaultCategories();
    final accounts = AccountRepository(db);
    final ids = <String>[];
    for (var i = 0; i < 5; i++) {
      ids.add(
        await accounts.create(
          name: 'A$i',
          type: 'bank',
          currency: Currency.lkr,
          openingBalanceMinor: 1000000,
        ),
      );
    }
    firstAccount = ids.first;
    final cats = (await db.select(db.categories).get())
        .where((c) => c.kind == 'expense')
        .toList();
    final created = DateTime(2020);
    await db.batch((b) {
      b.insertAll(db.transactions, [
        for (var i = 0; i < rows; i++)
          TransactionsCompanion.insert(
            id: 'tx$i',
            type: i % 9 == 0 ? 'income' : 'expense',
            amountMinor: 1000 + (i * 37) % 90000,
            currencyCode: 'LKR',
            accountId: ids[i % ids.length],
            categoryId: Value(cats[i % cats.length].id),
            merchant: Value('Merchant ${i % 200}'),
            occurredAt: now.subtract(Duration(hours: i)),
            createdAt: created,
            updatedAt: created,
          ),
      ]);
    });
  });
  tearDownAll(() => db.close());

  Future<int> timed(
    String label,
    Future<void> Function() f, {
    int limitMs = 2000,
  }) async {
    final sw = Stopwatch()..start();
    await f();
    sw.stop();
    // ignore: avoid_print
    print('perf $label: ${sw.elapsedMilliseconds} ms');
    expect(sw.elapsedMilliseconds, lessThan(limitMs), reason: label);
    return sw.elapsedMilliseconds;
  }

  test('account balances over $rows transactions', () async {
    await timed('balances', () async {
      final list = await AccountRepository(db).watchAll().first;
      expect(list.length, 5);
    });
  });

  test('first page of history, filtered and unfiltered', () async {
    final repo = TransactionRepository(db);
    await timed(
      'page 1',
      () async => expect(
        (await repo.watch(const TransactionFilter(), limit: 40).first).length,
        40,
      ),
      limitMs: 500,
    );
    await timed('page, account filter', () async {
      expect(
        (await repo
                .watch(TransactionFilter(accountIds: {firstAccount}), limit: 40)
                .first)
            .length,
        40,
      );
    }, limitMs: 500);
    await timed('page, text search', () async {
      expect(
        (await repo
                .watch(const TransactionFilter(query: 'Merchant 7'), limit: 40)
                .first)
            .isNotEmpty,
        isTrue,
      );
    });
  });

  test('dashboard month window and 1-year cash-flow window', () async {
    final repo = DashboardRepository(db);
    await timed('month', () async {
      final m = monthWindow(now);
      expect((await repo.watchFlow(m.from, m.to, 'LKR').first), isNotEmpty);
    }, limitMs: 500);
    await timed('year + bucketing', () async {
      final from = DateTime(now.year - 1, now.month, now.day);
      final txs = await repo.watchFlow(from, endOfDay(now), 'LKR').first;
      final points = buildCashFlow(txs, from, endOfDay(now));
      expect(points, isNotEmpty);
    });
  });

  test('full export fetch of every row', () async {
    await timed('fetchAll', () async {
      final all = await TransactionRepository(
        db,
      ).fetchAll(const TransactionFilter());
      expect(all.length, rows);
    }, limitMs: 6000);
  });

  test('the history and balance queries use indexes, not full scans', () async {
    Future<String> plan(String sql, [List<Variable> v = const []]) async {
      final r = await db
          .customSelect('EXPLAIN QUERY PLAN $sql', variables: v)
          .get();
      return r.map((e) => e.read<String>('detail')).join(' | ');
    }

    final byAccount = await plan(
      "SELECT SUM(amount_minor) FROM transactions WHERE account_id = 'x' AND type = 'income'",
    );
    expect(byAccount, contains('idx_tx_account_date'));
    final byDate = await plan(
      'SELECT * FROM transactions WHERE occurred_at BETWEEN 1 AND 2',
    );
    expect(byDate, contains('idx_tx_date'));
    final transfers = await plan(
      "SELECT SUM(amount_minor) FROM transactions WHERE to_account_id = 'x'",
    );
    expect(transfers, contains('idx_tx_to_account'));
    final splits = await plan(
      "SELECT * FROM transaction_splits WHERE transaction_id = 'x'",
    );
    expect(splits, contains('idx_splits_tx'));
  });
}
