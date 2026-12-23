import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../dashboard/domain/dashboard_calculations.dart';
import '../../recurring_transactions/domain/recurrence.dart';

/// A bill's or subscription's next due date that was moved back because the
/// payment that advanced it was deleted. Kept so an undo can move it forward
/// again.
class DueRollback {
  const DueRollback({
    required this.kind,
    required this.obligationId,
    required this.advancedTo,
    required this.restoredTo,
  });

  /// `bill` or `subscription`.
  final String kind;
  final String obligationId;

  /// The due date after the payment (null once a one-off bill was paid).
  final DateTime? advancedTo;

  /// The due date that the deleted payment covered.
  final DateTime restoredTo;
}

bool _sameDay(DateTime? a, DateTime? b) =>
    a == null || b == null ? a == b : startOfDay(a) == startOfDay(b);

/// When a payment is removed, the bill or subscription it paid becomes due
/// again, but only if that payment is the one that produced the current due
/// date. If later periods were paid afterwards the due date is left alone
/// (moving it back would ask the user to pay a period twice).
Future<List<DueRollback>> rollBackDueDates(
  AppDatabase db,
  Iterable<ObligationPayment> payments,
) async {
  final out = <DueRollback>[];
  for (final p in payments) {
    final due = startOfDay(p.dueDate);
    if (p.kind == 'bill') {
      final b = await (db.select(
        db.bills,
      )..where((x) => x.id.equals(p.obligationId))).getSingleOrNull();
      if (b == null) continue;
      final f = b.recurrence == 'none' ? null : Frequency.parse(b.recurrence);
      final expected = f == null
          ? null
          : nextOccurrence(
              due,
              f,
              customDays: b.customDays ?? 1,
              anchorDay: b.anchorDay,
            );
      if (!_sameDay(b.nextDue, expected)) continue;
      await (db.update(db.bills)..where((x) => x.id.equals(b.id))).write(
        BillsCompanion(nextDue: Value(due), updatedAt: Value(DateTime.now())),
      );
      out.add(
        DueRollback(
          kind: 'bill',
          obligationId: b.id,
          advancedTo: expected,
          restoredTo: due,
        ),
      );
    } else if (p.kind == 'subscription') {
      final s = await (db.select(
        db.subscriptions,
      )..where((x) => x.id.equals(p.obligationId))).getSingleOrNull();
      if (s == null) continue;
      final expected = nextOccurrence(
        due,
        Frequency.parse(s.cycle),
        customDays: s.customDays ?? 1,
        anchorDay: s.anchorDay,
      );
      if (!_sameDay(s.nextRenewal, expected)) continue;
      await (db.update(
        db.subscriptions,
      )..where((x) => x.id.equals(s.id))).write(
        SubscriptionsCompanion(
          nextRenewal: Value(due),
          updatedAt: Value(DateTime.now()),
        ),
      );
      out.add(
        DueRollback(
          kind: 'subscription',
          obligationId: s.id,
          advancedTo: expected,
          restoredTo: due,
        ),
      );
    }
  }
  return out;
}

/// Undo of [rollBackDueDates]: moves the due date forward again, provided it
/// is still where the rollback put it.
Future<void> reapplyDueDates(
  AppDatabase db,
  Iterable<DueRollback> rollbacks,
) async {
  for (final r in rollbacks) {
    if (r.kind == 'bill') {
      final b = await (db.select(
        db.bills,
      )..where((x) => x.id.equals(r.obligationId))).getSingleOrNull();
      if (b == null || !_sameDay(b.nextDue, r.restoredTo)) continue;
      await (db.update(db.bills)..where((x) => x.id.equals(b.id))).write(
        BillsCompanion(
          nextDue: Value(r.advancedTo),
          updatedAt: Value(DateTime.now()),
        ),
      );
    } else {
      final s = await (db.select(
        db.subscriptions,
      )..where((x) => x.id.equals(r.obligationId))).getSingleOrNull();
      if (s == null || !_sameDay(s.nextRenewal, r.restoredTo)) continue;
      await (db.update(
        db.subscriptions,
      )..where((x) => x.id.equals(s.id))).write(
        SubscriptionsCompanion(
          nextRenewal: Value(r.advancedTo ?? s.nextRenewal),
          updatedAt: Value(DateTime.now()),
        ),
      );
    }
  }
}
