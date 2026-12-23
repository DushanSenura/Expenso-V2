import 'package:drift/drift.dart' show Value;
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

  for (final from in [1, 2, 3, 4, 5, 6, 7, 8, 9]) {
    test(
      'upgrades a version $from database to the current schema and keeps its data',
      () async {
        final raw = await currentDb();
        // Undo everything added after [from].
        raw.execute('DROP INDEX IF EXISTS idx_categories_parent');
        raw.execute('ALTER TABLE categories DROP COLUMN parent_id');
        if (from < 9 && from >= 2) {
          raw.execute('DROP INDEX IF EXISTS idx_audit_created');
          raw.execute('DROP INDEX IF EXISTS idx_audit_entity');
        }
        if (from < 8 && from >= 2) {
          raw.execute('ALTER TABLE tags DROP COLUMN color_value');
          raw.execute('ALTER TABLE tags DROP COLUMN is_archived');
        }
        if (from < 7) raw.execute('DROP TABLE merchants');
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
        if (from < 7) {
          expect(
            tables(raw),
            isNot(contains('merchants')),
            reason: 'precondition',
          );
        }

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
          'merchants',
        ]) {
          expect(now, contains(t), reason: 'v$from should gain $t');
        }
        final cols = [
          for (final r in raw.select('PRAGMA table_info(transactions)'))
            r['name'] as String,
        ];
        expect(cols, contains('receipt_file'));
        final catCols = [
          for (final r in raw.select('PRAGMA table_info(categories)'))
            r['name'] as String,
        ];
        expect(catCols, contains('parent_id'), reason: 'v10 adds parent_id');
        expect(
          raw
              .select(
                'SELECT COUNT(*) c FROM categories WHERE parent_id IS NOT NULL',
              )
              .first['c'],
          0,
          reason: 'existing categories stay top-level',
        );
        expect(
          raw.select('PRAGMA user_version').first.values.first,
          db.schemaVersion,
        );
        expect(raw.select('PRAGMA foreign_key_check'), isEmpty);
        final idx = [
          for (final r in raw.select(
            "SELECT name FROM sqlite_master WHERE type='index'",
          ))
            r['name'] as String,
        ];
        expect(idx, containsAll(['idx_audit_created', 'idx_audit_entity']));
      },
    );
  }

  test('v6 to v7 builds the merchant directory from existing history', () async {
    final raw = await currentDb();
    final db0 = AppDatabase.forTesting(
      NativeDatabase.opened(raw, closeUnderlyingOnClose: false),
    );
    final acct = (await db0.select(db0.accounts).get()).single.id;
    for (final m in ['Keells', 'keells', 'Keells', 'Uber', null, '  ']) {
      await db0
          .into(db0.transactions)
          .insert(
            TransactionsCompanion.insert(
              id: 'tx${DateTime.now().microsecondsSinceEpoch}${m ?? 'n'}',
              type: 'expense',
              amountMinor: 100,
              currencyCode: 'LKR',
              accountId: acct,
              merchant: Value(m),
              occurredAt: DateTime(2026, 3, 1),
              createdAt: DateTime(2026, 3, 1),
              updatedAt: DateTime(2026, 3, 1),
            ),
          );
    }
    await db0.close();
    raw.execute('DROP TABLE merchants');
    raw.execute('ALTER TABLE tags DROP COLUMN color_value');
    raw.execute('ALTER TABLE tags DROP COLUMN is_archived');
    raw.execute('DROP INDEX IF EXISTS idx_categories_parent');
    raw.execute('ALTER TABLE categories DROP COLUMN parent_id');
    raw.execute('PRAGMA user_version = 6');

    final db = AppDatabase.forTesting(
      NativeDatabase.opened(raw, closeUnderlyingOnClose: false),
    );
    addTearDown(db.close);
    final names =
        (await db.select(db.merchants).get()).map((m) => m.name).toList()
          ..sort();
    expect(names, ['Keells', 'Uber']); // most frequent spelling, no duplicates
    expect((await db.select(db.transactions).get()).length, 6); // untouched
    expect(raw.select('PRAGMA foreign_key_check'), isEmpty);
    // The case-insensitive unique index is in place.
    expect(
      () => raw.execute(
        "INSERT INTO merchants (id, name, is_archived, created_at) VALUES ('x', 'UBER', 0, 0)",
      ),
      throwsA(anything),
    );
  });

  test('v7 to v8 keeps existing tags and their transaction links', () async {
    final raw = await currentDb();
    final db0 = AppDatabase.forTesting(
      NativeDatabase.opened(raw, closeUnderlyingOnClose: false),
    );
    final acct = (await db0.select(db0.accounts).get()).single.id;
    await db0
        .into(db0.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: 'tx1',
            type: 'expense',
            amountMinor: 100,
            currencyCode: 'LKR',
            accountId: acct,
            occurredAt: DateTime(2026, 3, 1),
            createdAt: DateTime(2026, 3, 1),
            updatedAt: DateTime(2026, 3, 1),
          ),
        );
    await db0
        .into(db0.tags)
        .insert(TagsCompanion.insert(id: 'g1', name: 'food'));
    await db0
        .into(db0.transactionTags)
        .insert(
          TransactionTagsCompanion.insert(transactionId: 'tx1', tagId: 'g1'),
        );
    await db0.close();
    raw.execute('ALTER TABLE tags DROP COLUMN color_value');
    raw.execute('ALTER TABLE tags DROP COLUMN is_archived');
    raw.execute('DROP INDEX IF EXISTS idx_categories_parent');
    raw.execute('ALTER TABLE categories DROP COLUMN parent_id');
    raw.execute('PRAGMA user_version = 7');

    final db = AppDatabase.forTesting(
      NativeDatabase.opened(raw, closeUnderlyingOnClose: false),
    );
    addTearDown(db.close);
    final tag = (await db.select(db.tags).get()).single;
    expect(tag.name, 'food');
    expect(tag.isArchived, isFalse);
    expect(tag.colorValue, isNull);
    expect((await db.select(db.transactionTags).get()).single.tagId, 'g1');
    expect(raw.select('PRAGMA foreign_key_check'), isEmpty);
  });
}
