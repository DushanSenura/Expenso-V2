import 'dart:io';

import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/database/integrity.dart';
import 'package:expenso_v2/core/services/receipt_store.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/analytics/data/analytics_repository.dart';
import 'package:expenso_v2/features/analytics/domain/net_worth.dart';
import 'package:expenso_v2/features/backup/data/backup_service.dart';
import 'package:expenso_v2/features/dashboard/data/dashboard_repository.dart';
import 'package:expenso_v2/features/dashboard/domain/dashboard_calculations.dart';
import 'package:expenso_v2/features/merchants/data/merchant_repository.dart';
import 'package:expenso_v2/features/tags/data/tag_repository.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/dataset.dart';

/// Runs the hot paths against 1k, 5k, 20k and 50k fictional transactions
/// (about 8 years of heavy use at the top end). Limits are generous: this is
/// debug-mode Dart on a CI machine, and the point is to catch a missing index
/// or an accidental full-table load, which would miss them by a wide margin.
/// Timings are printed so regressions are visible before they fail.
void main() {
  for (final n in [1000, 5000, 20000, 50000]) {
    group('$n transactions', () {
      late AppDatabase db;
      late Dataset ds;
      final now = DateTime.now();

      setUpAll(() async {
        db = AppDatabase.forTesting(NativeDatabase.memory());
        ds = await Dataset.build(db, n);
      });
      tearDownAll(() => db.close());

      Future<T> timed<T>(
        String what,
        Future<T> Function() f,
        int limitMs,
      ) async {
        final sw = Stopwatch()..start();
        final r = await f();
        // ignore: avoid_print
        print('scale $n · $what: ${sw.elapsedMilliseconds} ms');
        expect(
          sw.elapsedMilliseconds,
          lessThan(limitMs),
          reason: '$what at $n rows',
        );
        return r;
      }

      test('dataset is what it claims to be', () async {
        final c = await db
            .customSelect('SELECT COUNT(*) AS n FROM transactions')
            .getSingle();
        expect(c.read<int>('n'), n);
        expect((await DatabaseIntegrity(db).check()).healthy, isTrue);
      });

      test('everyday screens stay quick', () async {
        final tr = TransactionRepository(db);
        await timed(
          'balances',
          () => AccountRepository(db).watchAll().first,
          600,
        );
        await timed(
          'history page 1',
          () => tr.watch(const TransactionFilter(), limit: 40).first,
          500,
        );
        await timed(
          'history, account filter',
          () => tr
              .watch(
                TransactionFilter(accountIds: {ds.accountIds[0]}),
                limit: 40,
              )
              .first,
          500,
        );
        await timed(
          'history, text search',
          () => tr
              .watch(const TransactionFilter(query: 'Merchant 7'), limit: 40)
              .first,
          1500,
        );
        final m = monthWindow(now);
        await timed(
          'dashboard month',
          () => DashboardRepository(db).watchFlow(m.from, m.to, 'LKR').first,
          800,
        );
        await timed(
          'merchant directory',
          () => MerchantRepository(db).watchDirectory().first,
          1500,
        );
        await timed(
          'tag directory',
          () => TagRepository(db).watchDirectory().first,
          1500,
        );
      });

      test('reports and health do not load every transaction', () async {
        final repo = AnalyticsRepository(db);
        final from = DateTime(now.year, now.month - 11, 1);
        final ledger = await timed(
          'net-worth ledger (13 points)',
          () => repo.ledger(netWorthDates(from, now)),
          1500,
        );
        expect(ledger.ats.length, 12);
        await timed('earliest transaction', repo.earliestTransaction, 300);
        await timed(
          'six-month trend',
          () => repo.monthlyTrend(
            DateTime(now.year, now.month - 5, 1),
            now,
            'LKR',
          ),
          1500,
        );
        final accounts = (await AccountRepository(
          db,
        ).watchAll().first).map((a) => a.account).toList();
        await timed('net-worth series', () async {
          return netWorthSeries(
            ledger: ledger,
            currencyCode: 'LKR',
            accounts: accounts,
            deposits: const [],
          );
        }, 100);
      });

      test('rebuilding the merchant directory (migration / restore)', () async {
        await db.customStatement('DELETE FROM merchants');
        await timed('merchant backfill', db.backfillMerchants, 4000);
        final c = await db
            .customSelect('SELECT COUNT(*) AS n FROM merchants')
            .getSingle();
        expect(c.read<int>('n'), 200);
      });

      test('a single write is instant', () async {
        final tr = TransactionRepository(db);
        late String id;
        await timed('add', () async {
          id = await tr.add(
            TransactionInput(
              type: 'expense',
              amountMinor: 1234,
              currencyCode: 'LKR',
              accountId: ds.accountIds[0],
              categoryId: ds.categoryIds[0],
              merchant: 'Merchant 3',
              occurredAt: now,
            ),
          );
        }, 400);
        await timed('delete', () => tr.delete(id), 400);
      });

      test('export, integrity check and backup round trip', () async {
        await timed(
          'export fetchAll',
          () async => expect(
            (await TransactionRepository(
              db,
            ).fetchAll(const TransactionFilter())).length,
            n,
          ),
          9000,
        );
        await timed(
          'integrity check',
          () async =>
              expect((await DatabaseIntegrity(db).check()).healthy, isTrue),
          3000,
        );
        final dir = await Directory.systemTemp.createTemp('scale_');
        addTearDown(() => dir.delete(recursive: true));
        SharedPreferences.setMockInitialValues({});
        final svc = BackupService(
          db,
          DirectoryReceiptStore(Directory('${dir.path}/r')),
          await SharedPreferences.getInstance(),
          kdfIterations: 1000,
        );
        final bytes = await timed(
          'backup create',
          () => svc.createBackup(),
          6000,
        );
        final preview = await timed(
          'backup inspect',
          () => svc.inspect(bytes),
          4000,
        );
        final before = await db
            .customSelect('SELECT COUNT(*) AS n FROM transactions')
            .getSingle();
        await timed('backup restore', () => svc.restore(preview), 20000);
        final after = await db
            .customSelect('SELECT COUNT(*) AS n FROM transactions')
            .getSingle();
        expect(after.read<int>('n'), before.read<int>('n'));
        expect((await DatabaseIntegrity(db).check()).healthy, isTrue);
      });
    });
  }
}
