import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/utils/ids.dart';
import '../../dashboard/domain/dashboard_calculations.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/domain/transaction_input.dart';

class ObligationKind {
  const ObligationKind._();
  static const bill = 'bill';
  static const subscription = 'subscription';
}

/// Records one payment of a bill or subscription renewal, optionally as an
/// expense transaction, in a single database transaction. A given due date
/// can be recorded only once, so double-paying cannot happen by accident.
class PaymentRecorder {
  PaymentRecorder(this._db, this._tx);
  final AppDatabase _db;
  final TransactionRepository _tx;

  Future<String?> _defaultCategory() async {
    final c =
        await (_db.select(_db.categories)..where(
              (c) =>
                  c.name.equals('Bills & Utilities') & c.kind.equals('expense'),
            ))
            .getSingleOrNull();
    if (c != null) return c.id;
    final any =
        await (_db.select(_db.categories)
              ..where(
                (c) => c.kind.equals('expense') & c.isArchived.equals(false),
              )
              ..limit(1))
            .getSingleOrNull();
    return any?.id;
  }

  /// Returns the created transaction id (null when [accountId] is null and
  /// the payment is only noted, e.g. paid outside the tracked accounts).
  Future<String?> pay({
    required String kind,
    required String obligationId,
    required String name,
    required DateTime dueDate,
    required int amountMinor,
    required String currencyCode,
    String? accountId,
    String? categoryId,
    DateTime? paidAt,
  }) {
    final due = startOfDay(dueDate);
    return _db.transaction(() async {
      final dupe =
          await (_db.select(_db.obligationPayments)..where(
                (p) =>
                    p.kind.equals(kind) &
                    p.obligationId.equals(obligationId) &
                    p.dueDate.equals(due),
              ))
              .getSingleOrNull();
      if (dupe != null) {
        throw const FinanceException('This payment has already been recorded.');
      }
      String? txId;
      if (accountId != null) {
        final cat = categoryId ?? await _defaultCategory();
        if (cat == null) throw const FinanceException('Choose a category.');
        txId = await _tx.add(
          TransactionInput(
            type: TxType.expense,
            amountMinor: amountMinor,
            currencyCode: currencyCode,
            accountId: accountId,
            categoryId: cat,
            merchant: name,
            description: 'Payment: $name',
            occurredAt: paidAt ?? DateTime.now(),
          ),
        );
      }
      final id = newId();
      await _db
          .into(_db.obligationPayments)
          .insert(
            ObligationPaymentsCompanion.insert(
              id: id,
              kind: kind,
              obligationId: obligationId,
              dueDate: due,
              amountMinor: amountMinor,
              currencyCode: currencyCode,
              transactionId: Value(txId),
              paidAt: paidAt ?? DateTime.now(),
            ),
          );
      await _db.audit(kind, obligationId, 'pay', due.toIso8601String());
      return txId;
    });
  }
}
