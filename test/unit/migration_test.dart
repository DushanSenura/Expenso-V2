import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

/// Simulates databases created by earlier app versions by creating today's
/// schema and then removing what each later version added, then opening the
/// result with the current app code (which must migrate it in place without
/// losing data).
void main() {
  Future<sql.Database> currentDb() async {
    final raw = sql.sqlite3.openInMemory();
    final db = AppDatabase.forTesting(
      NativeDatabase.opened(raw, closeUnderlyingOnClose: false),
    );
    await db.seedDefaultCategories(); // forces creation
    await AccountRepository(db).create(
      name: 'Main',
      type: 'bank',
      currency: Currency.lkr,
      openingBalanceMinor: 12345,
    );
    await db.close();
    return raw;
  }

  List<String> tables(sql.Database raw) => [
    for (final r in raw.select(
      "SELECT name FROM sqlite_master WHERE type='table'",
    ))
      r['name'] as String,
  ];

  for (final from in [1, 2, 3, 4, 5]) {
    test(
      'upgrades a version $from database to the current schema and keeps its data',
      () async {
        final raw = await currentDb();
        // Undo everything added after [from].
        if (from < 6) raw.execute('DROP TABLE transaction_templates');
        if (from < 5) {
          raw.execute('DROP TABLE app_notifications');
          raw.execute('ALTER TABLE transactions DROP COLUMN receipt_file');
        }
        if (from < 4) {
          for (final t in [
            'obligation_payments',
            'recurring_occurrences',
            'recurring_rules',
            'subscriptions',
            'bills',
            'fixed_deposits',
          ]) {
            raw.execute('DROP TABLE $t');
          }
        }
        if (from < 3) {
          for (final t in [
            'rule_allocations',
            'savings_rules',
            'goal_contributions',
            'savings_goals',
            'budget_plans',
          ]) {
            raw.execute('DROP TABLE $t');
          }
        }
        if (from < 2) {
          for (final t in [
            'transaction_tags',
            'transaction_splits',
            'tags',
            'audit_logs',
          ]) {
            raw.execute('DROP TABLE $t');
          }
        }
        raw.execute('PRAGMA user_version = $from');
        expect(
          tables(raw),
          isNot(contains('transaction_templates')),
          reason: 'precondition',
        );

        final db = AppDatabase.forTesting(
          NativeDatabase.opened(raw, closeUnderlyingOnClose: false),
        );
        addTearDown(db.close);
        final accounts = await AccountRepository(db).watchAll().first;
        expect(accounts.single.account.name, 'Main');
        expect(accounts.single.balanceMinor, 12345);

        final now = tables(raw);
        for (final t in [
          'transaction_splits',
          'tags',
          'audit_logs',
          'budget_plans',
          'savings_goals',
          'subscriptions',
          'bills',
          'fixed_deposits',
          'app_notifications',
          'transaction_templates',
          'recurring_rules',
        ]) {
          expect(now, contains(t), reason: 'v$from should gain $t');
        }
        final cols = [
          for (final r in raw.select('PRAGMA table_info(transactions)'))
            r['name'] as String,
        ];
        expect(cols, contains('receipt_file'));
        expect(
          raw.select('PRAGMA user_version').first.values.first,
          db.schemaVersion,
        );
        expect(raw.select('PRAGMA foreign_key_check'), isEmpty);
      },
    );
  }
}
