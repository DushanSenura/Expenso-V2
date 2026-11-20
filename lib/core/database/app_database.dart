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
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _createIndexes();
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
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await seedDefaultCategories();
    },
  );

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
