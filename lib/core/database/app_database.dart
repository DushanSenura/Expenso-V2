import 'package:drift/drift.dart';

import '../utils/ids.dart';
import 'database_connection.dart';
import 'default_categories.dart';
import 'tables/core_tables.dart';
import 'tables/finance_tables.dart';
import 'tables/obligation_tables.dart';
import 'tables/planning_tables.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Profiles,
    Accounts,
    Categories,
    Merchants,
    Transactions,
    AppSettings,
    TransactionSplits,
    Tags,
    TransactionTags,
    AuditLogs,
    BudgetPlans,
    SavingsGoals,
    GoalContributions,
    SavingsRules,
    RuleAllocations,
    Subscriptions,
    Bills,
    ObligationPayments,
    RecurringRules,
    RecurringOccurrences,
    FixedDeposits,
    AppNotifications,
    TransactionTemplates,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(openConnection());

  /// For tests: pass an in-memory executor.
  AppDatabase.forTesting(super.e);

  @override
  int get schemaVersion => 10;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _createIndexes();
      await _createMerchantIndex();
      await _createAuditIndexes();
      await _createCategoryIndex();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(transactionSplits);
        await m.createTable(tags);
        await m.createTable(transactionTags);
        await m.createTable(auditLogs);
      }
      if (from < 3) {
        await m.createTable(budgetPlans);
        await m.createTable(savingsGoals);
        await m.createTable(goalContributions);
        await m.createTable(savingsRules);
        await m.createTable(ruleAllocations);
      }
      if (from < 4) {
        await m.createTable(subscriptions);
        await m.createTable(bills);
        await m.createTable(obligationPayments);
        await m.createTable(recurringRules);
        await m.createTable(recurringOccurrences);
        await m.createTable(fixedDeposits);
      }
      if (from < 5) {
        await m.addColumn(transactions, transactions.receiptFile);
        await m.createTable(appNotifications);
      }
      if (from < 6) {
        await m.createTable(transactionTemplates);
      }
      if (from < 7) {
        await m.createTable(merchants);
        await _createMerchantIndex();
        await backfillMerchants();
      }
      if (from < 8) {
        // Tags created by the v2 migration already carry these columns.
        if (from >= 2) {
          await m.addColumn(tags, tags.colorValue);
          await m.addColumn(tags, tags.isArchived);
        }
      }
      if (from < 9) await _createAuditIndexes();
      if (from < 10) {
        // Additive: existing categories keep their ids and become top-level.
        await m.addColumn(categories, categories.parentId);
        await _createCategoryIndex();
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await seedDefaultCategories();
    },
  );

  Future<void> _createAuditIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_audit_created ON audit_logs(created_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_audit_entity '
      'ON audit_logs(entity_type, entity_id)',
    );
  }

  Future<void> _createCategoryIndex() => customStatement(
    'CREATE INDEX IF NOT EXISTS idx_categories_parent ON categories(parent_id)',
  );

  Future<void> _createMerchantIndex() => customStatement(
    'CREATE UNIQUE INDEX IF NOT EXISTS idx_merchants_name '
    'ON merchants(name COLLATE NOCASE)',
  );

  /// Adds a directory entry for every merchant name used by a transaction but
  /// missing from the directory (case-insensitive). Idempotent; uses the most
  /// frequent spelling of each name. Used by the v7 migration and after a
  /// restore from an older backup.
  Future<void> backfillMerchants() async {
    final rows = await customSelect(
      'SELECT TRIM(merchant) AS name, COUNT(*) AS n FROM transactions '
      "WHERE merchant IS NOT NULL AND TRIM(merchant) <> '' "
      'AND LOWER(TRIM(merchant)) NOT IN (SELECT LOWER(name) FROM merchants) '
      'GROUP BY TRIM(merchant)',
    ).get();
    final best = <String, (String, int)>{};
    for (final r in rows) {
      final name = r.read<String>('name');
      final n = r.read<int>('n');
      final k = name.toLowerCase();
      if (best[k] == null || n > best[k]!.$2) best[k] = (name, n);
    }
    if (best.isEmpty) return;
    final now = DateTime.now();
    await batch((b) {
      b.insertAll(merchants, [
        for (final e in best.values)
          MerchantsCompanion.insert(id: newId(), name: e.$1, createdAt: now),
      ]);
    });
  }

  Future<void> _createIndexes() async {
    await customStatement(
      'CREATE INDEX idx_tx_account_date ON transactions(account_id, occurred_at)',
    );
    await customStatement(
      'CREATE INDEX idx_tx_date ON transactions(occurred_at)',
    );
    await customStatement(
      'CREATE INDEX idx_tx_to_account ON transactions(to_account_id)',
    );
    await customStatement(
      'CREATE INDEX idx_splits_tx ON transaction_splits(transaction_id)',
    );
  }

  /// Inserts the default categories when the table is empty (idempotent).
  Future<void> seedDefaultCategories() async {
    final count = await (select(categories)..limit(1)).get();
    if (count.isNotEmpty) return;
    final now = DateTime.now();
    await batch((b) {
      b.insertAll(categories, [
        for (final c in defaultCategories)
          CategoriesCompanion.insert(
            id: newId(),
            name: c.name,
            kind: c.kind,
            colorValue: c.color,
            iconKey: c.icon,
            createdAt: now,
          ),
      ]);
    });
  }
}
