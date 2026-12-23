import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';
import 'audit.dart';
import 'database_provider.dart';

enum IssueSeverity { info, warning, critical }

/// One kind of inconsistency found in the database.
class IntegrityIssue {
  const IntegrityIssue({
    required this.code,
    required this.severity,
    required this.title,
    required this.count,
    this.repairable = false,
    this.advice = '',
  });
  final String code;
  final IssueSeverity severity;
  final String title;
  final int count;

  /// A safe, automatic fix exists (see [DatabaseIntegrity.repair]).
  final bool repairable;
  final String advice;
}

class IntegrityReport {
  const IntegrityReport(this.issues, {required this.checkedAt});
  final List<IntegrityIssue> issues;
  final DateTime checkedAt;

  bool get healthy => issues.isEmpty;
  bool get hasCritical =>
      issues.any((i) => i.severity == IssueSeverity.critical);
  bool get canRepair => issues.any((i) => i.repairable);
}

/// Read-mostly health check of the ledger, plus the few fixes that are safe
/// to apply automatically. Never touches data it cannot fully explain, and
/// never prints record contents: only counts.
class DatabaseIntegrity {
  DatabaseIntegrity(this._db);
  final AppDatabase _db;

  Future<int> _count(String sql) async =>
      (await _db.customSelect(sql).getSingle()).read<int>('n');

  Future<IntegrityReport> check() async {
    final issues = <IntegrityIssue>[];
    void add(
      String code,
      IssueSeverity sev,
      String title,
      int n, {
      bool repairable = false,
      String advice = '',
    }) {
      if (n > 0) {
        issues.add(
          IntegrityIssue(
            code: code,
            severity: sev,
            title: title,
            count: n,
            repairable: repairable,
            advice: advice,
          ),
        );
      }
    }

    // SQLite's own structural check. "ok" is the only healthy answer.
    final integrity = await _db.customSelect('PRAGMA integrity_check').get();
    final bad = integrity
        .map((r) => r.read<String>('integrity_check'))
        .where((m) => m != 'ok')
        .length;
    add(
      'sqlite_integrity',
      IssueSeverity.critical,
      'The database file is damaged',
      bad,
      advice: 'Restore the most recent backup.',
    );

    final fk = await _db.customSelect('PRAGMA foreign_key_check').get();
    add(
      'foreign_keys',
      IssueSeverity.critical,
      'Records point at things that no longer exist',
      fk.length,
      advice: 'Restore the most recent backup.',
    );

    add(
      'payment_without_transaction',
      IssueSeverity.warning,
      'Bill or subscription payments whose transaction was removed',
      await _count(
        'SELECT COUNT(*) AS n FROM obligation_payments p '
        'WHERE p.transaction_id IS NOT NULL AND NOT EXISTS '
        '(SELECT 1 FROM transactions t WHERE t.id = p.transaction_id)',
      ),
      repairable: true,
      advice: 'Repair marks them unpaid again.',
    );
    add(
      'occurrence_without_transaction',
      IssueSeverity.warning,
      'Recurring items marked posted whose transaction was removed',
      await _count(
        'SELECT COUNT(*) AS n FROM recurring_occurrences o '
        'WHERE o.transaction_id IS NOT NULL AND NOT EXISTS '
        '(SELECT 1 FROM transactions t WHERE t.id = o.transaction_id)',
      ),
      repairable: true,
      advice: 'Repair returns them to pending so you can confirm or skip.',
    );
    add(
      'merchant_not_in_directory',
      IssueSeverity.info,
      'Merchant names missing from the merchant list',
      await _count(
        "SELECT COUNT(DISTINCT LOWER(TRIM(merchant))) AS n FROM transactions "
        "WHERE merchant IS NOT NULL AND TRIM(merchant) <> '' "
        'AND LOWER(TRIM(merchant)) NOT IN (SELECT LOWER(name) FROM merchants)',
      ),
      repairable: true,
      advice: 'Repair adds them to the list.',
    );
    add(
      'transfer_without_destination',
      IssueSeverity.critical,
      'Transfers with no destination account',
      await _count(
        "SELECT COUNT(*) AS n FROM transactions "
        "WHERE type = 'transfer' AND to_account_id IS NULL",
      ),
      advice: 'Edit or delete these transfers.',
    );
    add(
      'split_total_mismatch',
      IssueSeverity.warning,
      'Split transactions whose parts do not add up to the total',
      await _count(
        'SELECT COUNT(*) AS n FROM transactions t WHERE EXISTS '
        '(SELECT 1 FROM transaction_splits s WHERE s.transaction_id = t.id) '
        'AND t.amount_minor <> (SELECT SUM(s.amount_minor) '
        'FROM transaction_splits s WHERE s.transaction_id = t.id)',
      ),
      advice: 'Edit these transactions and re-enter the split.',
    );
    add(
      'currency_mismatch',
      IssueSeverity.warning,
      "Transactions in a different currency from their account",
      await _count(
        'SELECT COUNT(*) AS n FROM transactions t JOIN accounts a '
        'ON a.id = t.account_id WHERE a.currency_code <> t.currency_code',
      ),
      advice: 'Balances may be wrong until these are corrected.',
    );
    return IntegrityReport(issues, checkedAt: DateTime.now());
  }

  /// Applies every safe repair in one database transaction and records a
  /// single audit entry. Returns how many records were changed.
  Future<int> repair() async {
    var changed = 0;
    await _db.transaction(() async {
      // Same outcome as deleting the transaction through the app.
      changed += await _db.customUpdate(
        'DELETE FROM obligation_payments WHERE transaction_id IS NOT NULL '
        'AND NOT EXISTS (SELECT 1 FROM transactions t '
        'WHERE t.id = obligation_payments.transaction_id)',
        updates: {_db.obligationPayments},
        updateKind: UpdateKind.delete,
      );
      changed += await _db.customUpdate(
        "UPDATE recurring_occurrences SET status = 'pending', "
        'transaction_id = NULL WHERE transaction_id IS NOT NULL '
        'AND NOT EXISTS (SELECT 1 FROM transactions t '
        'WHERE t.id = recurring_occurrences.transaction_id)',
        updates: {_db.recurringOccurrences},
        updateKind: UpdateKind.update,
      );
      final before = await _count('SELECT COUNT(*) AS n FROM merchants');
      await _db.backfillMerchants();
      changed += await _count('SELECT COUNT(*) AS n FROM merchants') - before;
      await _db.audit('database', 'app', 'repair', '$changed record(s)');
    });
    return changed;
  }
}

final databaseIntegrityProvider = Provider(
  (ref) => DatabaseIntegrity(ref.watch(appDatabaseProvider)),
);
