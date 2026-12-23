import 'dart:io';

import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/database/database_encryption.dart';
import 'package:expenso_v2/core/database/integrity.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/analytics/data/analytics_repository.dart';
import 'package:expenso_v2/features/dashboard/data/dashboard_repository.dart';
import 'package:expenso_v2/features/dashboard/domain/dashboard_calculations.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/dataset.dart';

/// The same hot paths as scale_test.dart, but on a real file, once plain and
/// once encrypted, so the cost of encryption at rest is measured rather than
/// assumed. Timings are printed; the limits only catch a gross regression.
void main() {
  const key =
      '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';
  for (final n in [1000, 10000, 20000, 50000]) {
    test(
      '$n transactions: plain file vs encrypted file',
      () async {
        final dir = Directory.systemTemp.createTempSync('expenso_scale_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final now = DateTime.now();
        final results = <String, Map<String, int>>{};

        for (final encrypted in [false, true]) {
          final label = encrypted ? 'encrypted' : 'plain';
          final file = File('${dir.path}/$label.sqlite');
          final db = AppDatabase.forTesting(
            NativeDatabase(
              file,
              setup: encrypted
                  ? (raw) => DatabaseEncryption.unlock(raw, key)
                  : null,
            ),
          );
          final t = <String, int>{};
          Future<void> time(String what, Future<Object?> Function() f) async {
            final sw = Stopwatch()..start();
            await f();
            t[what] = sw.elapsedMilliseconds;
          }

          final sw = Stopwatch()..start();
          final ds = await Dataset.build(db, n);
          t['build'] = sw.elapsedMilliseconds;
          final tr = TransactionRepository(db);
          await time('balances', () => AccountRepository(db).watchAll().first);
          await time(
            'history page',
            () => tr.watch(const TransactionFilter(), limit: 40).first,
          );
          await time(
            'account filter',
            () => tr
                .watch(
                  TransactionFilter(accountIds: {ds.accountIds[0]}),
                  limit: 40,
                )
                .first,
          );
          await time(
            'text search',
            () => tr
                .watch(const TransactionFilter(query: 'Merchant 7'), limit: 40)
                .first,
          );
          final m = monthWindow(now);
          await time(
            'dashboard month',
            () => DashboardRepository(db).watchFlow(m.from, m.to, 'LKR').first,
          );
          await time(
            'six-month trend',
            () => AnalyticsRepository(
              db,
            ).monthlyTrend(DateTime(now.year, now.month - 5, 1), now, 'LKR'),
          );
          await time('integrity check', () => DatabaseIntegrity(db).check());
          expect((await DatabaseIntegrity(db).check()).healthy, isTrue);
          await db.close();
          t['file KB'] = file.lengthSync() ~/ 1024;
          results[label] = t;

          if (encrypted) {
            final head = file.openSync();
            final bytes = head.readSync(15);
            head.closeSync();
            expect(String.fromCharCodes(bytes), isNot('SQLite format 3'));
          }
        }

        final buf = StringBuffer(
          'scale-file $n rows (ms; plain -> encrypted)\n',
        );
        for (final k in results['plain']!.keys) {
          final p = results['plain']![k]!;
          final e = results['encrypted']![k]!;
          buf.writeln('  $k: $p -> $e');
          if (k != 'file KB' && k != 'build') {
            expect(e, lessThan(p * 4 + 500), reason: '$k at $n rows');
          }
        }
        // ignore: avoid_print
        print(buf);
      },
      timeout: const Timeout(Duration(minutes: 8)),
    );
  }
}
