import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/utils/ids.dart';
import '../../bills/data/bill_repository.dart';
import '../../bills/data/payment_recorder.dart';
import '../../dashboard/domain/dashboard_calculations.dart';
import '../../recurring_transactions/domain/recurrence.dart';

class SubscriptionRepository {
  SubscriptionRepository(this._db, this._recorder);
  final AppDatabase _db;
  final PaymentRecorder _recorder;

  Stream<List<Subscription>> watchAll() =>
      (_db.select(_db.subscriptions)..orderBy([
            (s) => OrderingTerm.desc(s.isActive),
            (s) => OrderingTerm.asc(s.nextRenewal),
          ]))
          .watch();

  Stream<Subscription?> watchOne(String id) => (_db.select(
    _db.subscriptions,
  )..where((s) => s.id.equals(id))).watchSingleOrNull();

  /// Payments newest first: also the record of cost changes over time.
  Stream<List<ObligationPayment>> watchPayments(String id) =>
      (_db.select(_db.obligationPayments)
            ..where(
              (p) =>
                  p.kind.equals(ObligationKind.subscription) &
                  p.obligationId.equals(id),
            )
            ..orderBy([(p) => OrderingTerm.desc(p.dueDate)]))
          .watch();

  void _validate(String name, int amount, Frequency f, int? customDays) {
    if (name.trim().isEmpty) throw const FinanceException('Enter a name.');
    if (amount <= 0) {
      throw const FinanceException('The amount must be greater than zero.');
    }
    if (f == Frequency.daily) {
      throw const FinanceException('Choose a billing cycle.');
    }
    if (f == Frequency.custom && (customDays ?? 0) < 1) {
      throw const FinanceException('Enter the number of days in the cycle.');
    }
  }

  Future<String> create({
    required String name,
    required int amountMinor,
    required String currencyCode,
    required Frequency cycle,
    int? customDays,
    required DateTime nextRenewal,
    String? accountId,
    String? categoryId,
    int reminderDays = 3,
    String? notes,
  }) async {
    _validate(name, amountMinor, cycle, customDays);
    final id = newId();
    final now = DateTime.now();
    final due = startOfDay(nextRenewal);
    await _db.transaction(() async {
      await _db
          .into(_db.subscriptions)
          .insert(
            SubscriptionsCompanion.insert(
              id: id,
              name: name.trim(),
              amountMinor: amountMinor,
              currencyCode: currencyCode,
              cycle: cycle.name,
              customDays: Value(cycle == Frequency.custom ? customDays : null),
              anchorDay: due.day,
              nextRenewal: due,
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
      await _db.audit('subscription', id, 'create');
    });
    return id;
  }

  Future<void> update(
    String id, {
    required String name,
    required int amountMinor,
    required Frequency cycle,
    int? customDays,
    required DateTime nextRenewal,
    String? accountId,
    String? categoryId,
    int reminderDays = 3,
    String? notes,
  }) async {
    _validate(name, amountMinor, cycle, customDays);
    final due = startOfDay(nextRenewal);
    await _db.transaction(() async {
      await (_db.update(
        _db.subscriptions,
      )..where((s) => s.id.equals(id))).write(
        SubscriptionsCompanion(
          name: Value(name.trim()),
          amountMinor: Value(amountMinor),
          cycle: Value(cycle.name),
          customDays: Value(cycle == Frequency.custom ? customDays : null),
          anchorDay: Value(due.day),
          nextRenewal: Value(due),
          accountId: Value(accountId),
          categoryId: Value(categoryId),
          reminderDays: Value(reminderDays),
          notes: Value(notes?.trim().isEmpty ?? true ? null : notes!.trim()),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _db.audit('subscription', id, 'update');
    });
  }

  /// Cancelling keeps all history; it only stops future renewals.
  Future<void> setActive(String id, bool active) async {
    await (_db.update(_db.subscriptions)..where((s) => s.id.equals(id))).write(
      SubscriptionsCompanion(
        isActive: Value(active),
        cancelledAt: Value(active ? null : DateTime.now()),
        updatedAt: Value(DateTime.now()),
      ),
    );
    await _db.audit('subscription', id, active ? 'resume' : 'cancel');
  }

  /// Records the renewal due on [Subscription.nextRenewal] and moves to the
  /// following one.
  Future<void> recordRenewal(
    String id, {
    int? amountMinor,
    bool recordExpense = true,
  }) {
    return _db.transaction(() async {
      final s = await (_db.select(
        _db.subscriptions,
      )..where((x) => x.id.equals(id))).getSingle();
      if (!s.isActive) {
        throw const FinanceException('This subscription is cancelled.');
      }
      final amount = amountMinor ?? s.amountMinor;
      if (amount <= 0) {
        throw const FinanceException('The amount must be greater than zero.');
      }
      await _recorder.pay(
        kind: ObligationKind.subscription,
        obligationId: id,
        name: s.name,
        dueDate: s.nextRenewal,
        amountMinor: amount,
        currencyCode: s.currencyCode,
        accountId: recordExpense ? s.accountId : null,
        categoryId: s.categoryId,
      );
      final next = nextOccurrence(
        s.nextRenewal,
        Frequency.parse(s.cycle),
        customDays: s.customDays ?? 1,
        anchorDay: s.anchorDay,
      );
      await (_db.update(
        _db.subscriptions,
      )..where((x) => x.id.equals(id))).write(
        SubscriptionsCompanion(
          nextRenewal: Value(next),
          updatedAt: Value(DateTime.now()),
        ),
      );
    });
  }
}

final subscriptionRepositoryProvider = Provider(
  (ref) => SubscriptionRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(paymentRecorderProvider),
  ),
);

final subscriptionsProvider = StreamProvider<List<Subscription>>(
  (ref) => ref.watch(subscriptionRepositoryProvider).watchAll(),
);

final subscriptionProvider = StreamProvider.family<Subscription?, String>(
  (ref, id) => ref.watch(subscriptionRepositoryProvider).watchOne(id),
);

final subscriptionPaymentsProvider =
    StreamProvider.family<List<ObligationPayment>, String>(
      (ref, id) => ref.watch(subscriptionRepositoryProvider).watchPayments(id),
    );
