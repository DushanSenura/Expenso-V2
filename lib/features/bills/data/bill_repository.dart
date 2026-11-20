import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/utils/ids.dart';
import '../../dashboard/domain/dashboard_calculations.dart';
import '../../recurring_transactions/domain/recurrence.dart';
import '../../transactions/data/transaction_repository.dart';
import 'payment_recorder.dart';

class BillRepository {
  BillRepository(this._db, this._recorder);
  final AppDatabase _db;
  final PaymentRecorder _recorder;

  Stream<List<Bill>> watchAll({bool includeArchived = false}) {
    final q = _db.select(_db.bills)
      ..orderBy([
        (b) => OrderingTerm.asc(b.isArchived),
        (b) => OrderingTerm(expression: b.nextDue.isNull()),
        (b) => OrderingTerm.asc(b.nextDue),
      ]);
    if (!includeArchived) q.where((b) => b.isArchived.equals(false));
    return q.watch();
  }

  Stream<Bill?> watchOne(String id) => (_db.select(
    _db.bills,
  )..where((b) => b.id.equals(id))).watchSingleOrNull();

  Stream<List<ObligationPayment>> watchPayments(String id) =>
      (_db.select(_db.obligationPayments)
            ..where(
              (p) =>
                  p.kind.equals(ObligationKind.bill) &
                  p.obligationId.equals(id),
            )
            ..orderBy([(p) => OrderingTerm.desc(p.dueDate)]))
          .watch();

  void _validate(String name, int amount, Frequency? f, int? customDays) {
    if (name.trim().isEmpty) throw const FinanceException('Enter a bill name.');
    if (amount <= 0) {
      throw const FinanceException('The amount must be greater than zero.');
    }
    if (f == Frequency.custom && (customDays ?? 0) < 1) {
      throw const FinanceException(
        'Enter the number of days between payments.',
      );
    }
  }

  Future<String> create({
    required String name,
    required int amountMinor,
    required String currencyCode,
    required DateTime dueDate,
    Frequency? recurrence, // null = one-off
    int? customDays,
    String? accountId,
    String? categoryId,
    int reminderDays = 3,
    String? notes,
  }) async {
    _validate(name, amountMinor, recurrence, customDays);
    final id = newId();
    final now = DateTime.now();
    final due = startOfDay(dueDate);
    await _db.transaction(() async {
      await _db
          .into(_db.bills)
          .insert(
            BillsCompanion.insert(
              id: id,
              name: name.trim(),
              amountMinor: amountMinor,
              currencyCode: currencyCode,
              recurrence: recurrence?.name ?? 'none',
              customDays: Value(
                recurrence == Frequency.custom ? customDays : null,
              ),
              anchorDay: due.day,
              nextDue: Value(due),
              accountId: Value(accountId),
              categoryId: Value(categoryId),
              reminderDays: Value(reminderDays),
              notes: Value(
                notes?.trim().isEmpty ?? true ? null : notes!.trim(),
              ),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await _db.audit('bill', id, 'create');
    });
    return id;
  }

  Future<void> update(
    String id, {
    required String name,
    required int amountMinor,
    required DateTime dueDate,
    Frequency? recurrence,
    int? customDays,
    String? accountId,
    String? categoryId,
    int reminderDays = 3,
    String? notes,
  }) async {
    _validate(name, amountMinor, recurrence, customDays);
    final due = startOfDay(dueDate);
    await _db.transaction(() async {
      await (_db.update(_db.bills)..where((b) => b.id.equals(id))).write(
        BillsCompanion(
          name: Value(name.trim()),
          amountMinor: Value(amountMinor),
          recurrence: Value(recurrence?.name ?? 'none'),
          customDays: Value(recurrence == Frequency.custom ? customDays : null),
          anchorDay: Value(due.day),
          nextDue: Value(due),
          accountId: Value(accountId),
          categoryId: Value(categoryId),
          reminderDays: Value(reminderDays),
          notes: Value(notes?.trim().isEmpty ?? true ? null : notes!.trim()),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _db.audit('bill', id, 'update');
    });
  }

  Future<void> setArchived(String id, bool archived) async {
    await (_db.update(_db.bills)..where((b) => b.id.equals(id))).write(
      BillsCompanion(
        isArchived: Value(archived),
        updatedAt: Value(DateTime.now()),
      ),
    );
    await _db.audit('bill', id, archived ? 'archive' : 'unarchive');
  }

  /// Pays the current due date (optionally as an expense) and advances the
  /// bill to its next due date. Pass [recordExpense] false to only note the
  /// payment (for example when it was paid from an untracked account).
  Future<void> markPaid(
    String id, {
    int? amountMinor,
    bool recordExpense = true,
  }) {
    return _db.transaction(() async {
      final b = await (_db.select(
        _db.bills,
      )..where((x) => x.id.equals(id))).getSingle();
      final due = b.nextDue;
      if (due == null) {
        throw const FinanceException('This bill is already paid.');
      }
      final amount = amountMinor ?? b.amountMinor;
      if (amount <= 0) {
        throw const FinanceException('The amount must be greater than zero.');
      }
      await _recorder.pay(
        kind: ObligationKind.bill,
        obligationId: id,
        name: b.name,
        dueDate: due,
        amountMinor: amount,
        currencyCode: b.currencyCode,
        accountId: recordExpense ? b.accountId : null,
        categoryId: b.categoryId,
      );
      final f = b.recurrence == 'none' ? null : Frequency.parse(b.recurrence);
      final next = f == null
          ? null
          : nextOccurrence(
              due,
              f,
              customDays: b.customDays ?? 1,
              anchorDay: b.anchorDay,
            );
      await (_db.update(_db.bills)..where((x) => x.id.equals(id))).write(
        BillsCompanion(nextDue: Value(next), updatedAt: Value(DateTime.now())),
      );
    });
  }
}

final paymentRecorderProvider = Provider(
  (ref) => PaymentRecorder(
    ref.watch(appDatabaseProvider),
    ref.watch(transactionRepositoryProvider),
  ),
);

final billRepositoryProvider = Provider(
  (ref) => BillRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(paymentRecorderProvider),
  ),
);

final billsProvider = StreamProvider<List<Bill>>(
  (ref) => ref.watch(billRepositoryProvider).watchAll(),
);

final billProvider = StreamProvider.family<Bill?, String>(
  (ref, id) => ref.watch(billRepositoryProvider).watchOne(id),
);

final billPaymentsProvider =
    StreamProvider.family<List<ObligationPayment>, String>(
      (ref, id) => ref.watch(billRepositoryProvider).watchPayments(id),
    );
