import 'dart:math';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/analytics/data/analytics_repository.dart';
import 'package:expenso_v2/features/analytics/domain/analytics_calculations.dart';
import 'package:expenso_v2/features/analytics/domain/net_worth.dart';
import 'package:flutter_test/flutter_test.dart';

/// The database-side summaries must agree exactly with the original
/// in-memory calculations over the full transaction list.
void main() {
  late AppDatabase db;
  late List<Account> accounts;
  late List<FixedDeposit> deposits;
  final now = DateTime.now();

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.seedDefaultCategories();
    final rnd = Random(11);
    DateTime d(int daysAgo) => DateTime.fromMillisecondsSinceEpoch(
      now.subtract(Duration(days: daysAgo)).millisecondsSinceEpoch ~/
          1000 *
          1000,
    );
    final created = d(900);
    await db.batch((b) {
      b.insertAll(db.accounts, [
        AccountsCompanion.insert(
          id: 'cash',
          name: 'Cash',
          type: 'cash',
          currencyCode: 'LKR',
          openingBalanceMinor: const Value(100000),
          createdAt: created,
          updatedAt: created,
        ),
        AccountsCompanion.insert(
          id: 'bank',
          name: 'Bank',
          type: 'bank',
          currencyCode: 'LKR',
          openingBalanceMinor: const Value(5000000),
          createdAt: created,
          updatedAt: created,
        ),
        AccountsCompanion.insert(
          id: 'card',
          name: 'Card',
          type: 'creditCard',
          currencyCode: 'LKR',
          isLiability: const Value(true),
          createdAt: created,
          updatedAt: created,
        ),
        AccountsCompanion.insert(
          id: 'usd',
          name: 'Dollars',
          type: 'bank',
          currencyCode: 'USD',
          openingBalanceMinor: const Value(70000),
          createdAt: created,
          updatedAt: created,
        ),
        // Created long after its first transaction, and a hidden one.
        AccountsCompanion.insert(
          id: 'late',
          name: 'Late',
          type: 'bank',
          currencyCode: 'LKR',
          createdAt: d(10),
          updatedAt: d(10),
        ),
        AccountsCompanion.insert(
          id: 'hidden',
          name: 'Hidden',
          type: 'bank',
          currencyCode: 'LKR',
          includeInTotals: const Value(false),
          createdAt: created,
          updatedAt: created,
        ),
      ]);
      b.insertAll(db.fixedDeposits, [
        FixedDepositsCompanion.insert(
          id: 'fd1',
          institution: 'Test Bank',
          principalMinor: 2500000,
          currencyCode: 'LKR',
          rateBp: 900,
          startDate: d(300),
          maturityDate: d(-60),
          method: 'simple',
          closedAt: Value(d(100)),
          status: const Value('closed'),
          createdAt: created,
          updatedAt: created,
        ),
      ]);
    });
    const ids = ['cash', 'bank', 'card', 'usd', 'late', 'hidden'];
    final txs = <TransactionsCompanion>[];
    for (var i = 0; i < 1500; i++) {
      final kind = i % 7 == 0
          ? 'transfer'
          : (i % 5 == 0 ? 'income' : 'expense');
      final from = ids[rnd.nextInt(ids.length)];
      var to = ids[rnd.nextInt(ids.length)];
      if (to == from && i % 50 != 0) to = ids[(ids.indexOf(from) + 1) % 6];
      final cross = kind == 'transfer' && i % 3 == 0;
      txs.add(
        TransactionsCompanion.insert(
          id: 'q$i',
          type: kind,
          amountMinor: 100 + rnd.nextInt(900000),
          currencyCode: from == 'usd' ? 'USD' : 'LKR',
          accountId: from,
          toAccountId: Value(kind == 'transfer' ? to : null),
          toAmountMinor: Value(cross ? 5000 + rnd.nextInt(90000) : null),
          // a few in the future, the oldest 'late' one before it was created
          occurredAt: i < 3 ? d(-5 - i) : d(rnd.nextInt(850)),
          createdAt: created,
          updatedAt: created,
        ),
      );
    }
    await db.batch((b) => b.insertAll(db.transactions, txs));
    accounts = await db.select(db.accounts).get();
    deposits = await db.select(db.fixedDeposits).get();
  });
  tearDown(() => db.close());

  Future<List<Transaction>> all() => db.select(db.transactions).get();

  for (final cur in ['LKR', 'USD']) {
    test('net worth series matches netWorthHistory ($cur)', () async {
      final from = DateTime(now.year, now.month - 11, 1);
      final expected = netWorthHistory(
        from: from,
        to: now,
        currencyCode: cur,
        accounts: accounts,
        transactions: await all(),
        deposits: deposits,
      );
      final ledger = await AnalyticsRepository(
        db,
      ).ledger(netWorthDates(from, now));
      final got = netWorthSeries(
        ledger: ledger,
        currencyCode: cur,
        accounts: accounts,
        deposits: deposits,
      );
      expect(got.length, expected.length);
      for (var i = 0; i < got.length; i++) {
        expect(got[i].assets, expected[i].assets, reason: 'assets #$i');
        expect(got[i].liabilities, expected[i].liabilities, reason: 'liab #$i');
      }
    });

    test('a longer, older range matches too ($cur)', () async {
      final from = DateTime(now.year - 3, now.month, 1);
      final expected = netWorthHistory(
        from: from,
        to: now,
        currencyCode: cur,
        accounts: accounts,
        transactions: await all(),
        deposits: deposits,
      );
      final got = netWorthSeries(
        ledger: await AnalyticsRepository(db).ledger(netWorthDates(from, now)),
        currencyCode: cur,
        accounts: accounts,
        deposits: deposits,
      );
      expect(got.map((p) => p.net), expected.map((p) => p.net));
    });
  }

  test('earliest transaction matches', () async {
    final txs = await all();
    final min = txs
        .map((t) => t.occurredAt)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    expect(await AnalyticsRepository(db).earliestTransaction(), min);
  });

  test('no transactions: empty ledger, accounts still count', () async {
    await db.delete(db.transactions).go();
    final ledger = await AnalyticsRepository(db).ledger([now]);
    expect(ledger.earliest, isNull);
    final p = netWorthSeries(
      ledger: ledger,
      currencyCode: 'LKR',
      accounts: accounts,
      deposits: const [],
    ).single;
    expect(p.assets, 5100000); // cash + bank openings; hidden/late are 0
    expect(await AnalyticsRepository(db).earliestTransaction(), isNull);
  });

  test('six-month trend matches monthlyTrend', () async {
    final from = DateTime(now.year, now.month - 5, 1);
    final txs = (await all()).where((t) => t.currencyCode == 'LKR');
    final expected = monthlyTrend(txs, from, now);
    final got = await AnalyticsRepository(db).monthlyTrend(from, now, 'LKR');
    expect(got.length, expected.length);
    for (var i = 0; i < got.length; i++) {
      expect(got[i].month, expected[i].month);
      expect(got[i].income, expected[i].income, reason: 'income #$i');
      expect(got[i].expense, expected[i].expense, reason: 'expense #$i');
    }
  });

  test('changes tick when a transaction is written', () async {
    final repo = AnalyticsRepository(db);
    final ticks = <int>[];
    final sub = repo.watchTransactionChanges().listen(ticks.add);
    await pumpEventQueue();
    final before = ticks.length;
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: 'new',
            type: 'expense',
            amountMinor: 1,
            currencyCode: 'LKR',
            accountId: 'cash',
            occurredAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await pumpEventQueue();
    expect(ticks.length, greaterThan(before));
    await sub.cancel();
  });
}
