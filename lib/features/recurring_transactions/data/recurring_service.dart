import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/utils/ids.dart';
import '../../dashboard/domain/dashboard_calculations.dart';
import '../../transactions/data/transaction_repository.dart';
import '../../transactions/domain/transaction_input.dart';
import '../domain/recurrence.dart';

/// Recurring income/expense rules. Every due date is handled exactly once:
/// (rule, due date) is unique in the database, so reconciling repeatedly (on
/// launch, on resume, after edits) can never post a duplicate. The app can
/// only act while it runs, so overdue dates are caught up at the next launch.
class RecurringService {
  RecurringService(this._db, this._tx);
  final AppDatabase _db;
  final TransactionRepository _tx;

  static const _maxCatchUp = 400;

  Stream<List<RecurringRule>> watchRules() =>
      (_db.select(_db.recurringRules)..orderBy([
            (r) => OrderingTerm.asc(r.isPaused),
            (r) => OrderingTerm.asc(r.nextDue),
          ]))
          .watch();

  Stream<RecurringRule?> watchRule(String id) => (_db.select(
    _db.recurringRules,
  )..where((r) => r.id.equals(id))).watchSingleOrNull();

  Stream<List<RecurringOccurrence>> watchOccurrences({
    String? ruleId,
    String? status,
  }) =>
      (_db.select(_db.recurringOccurrences)
            ..where((o) {
              Expression<bool> c = const Constant(true);
              if (ruleId != null) c = c & o.ruleId.equals(ruleId);
              if (status != null) c = c & o.status.equals(status);
              return c;
            })
            ..orderBy([(o) => OrderingTerm.desc(o.dueDate)]))
          .watch();

  Future<void> _validate({
    required String type,
    required String name,
    required int amount,
    required String accountId,
    required String categoryId,
    required Frequency f,
    int? customDays,
    required DateTime start,
    DateTime? end,
  }) async {
    if (name.trim().isEmpty) throw const FinanceException('Enter a name.');
    if (amount <= 0) {
      throw const FinanceException('The amount must be greater than zero.');
    }
    if (f == Frequency.custom && (customDays ?? 0) < 1) {
      throw const FinanceException(
        'Enter the number of days between occurrences.',
      );
    }
    if (end != null && end.isBefore(start)) {
      throw const FinanceException(
        'The end date must not be before the start.',
      );
    }
    final acct = await (_db.select(
      _db.accounts,
    )..where((a) => a.id.equals(accountId))).getSingleOrNull();
    if (acct == null || acct.isArchived) {
      throw const FinanceException('Choose an active account.');
    }
    final cat = await (_db.select(
      _db.categories,
    )..where((c) => c.id.equals(categoryId))).getSingleOrNull();
    if (cat == null || cat.kind != type) {
      throw FinanceException('Choose an $type category.');
    }
  }

  Future<String> create({
    required String type,
    required String name,
    required int amountMinor,
    required String accountId,
    required String categoryId,
    required Frequency frequency,
    int? customDays,
    required DateTime startDate,
    DateTime? endDate,
    String? merchant,
    bool autoPost = false,
  }) async {
    await _validate(
      type: type,
      name: name,
      amount: amountMinor,
      accountId: accountId,
      categoryId: categoryId,
      f: frequency,
      customDays: customDays,
      start: startDate,
      end: endDate,
    );
    final acct = await (_db.select(
      _db.accounts,
    )..where((a) => a.id.equals(accountId))).getSingle();
    final id = newId();
    final now = DateTime.now();
    final start = startOfDay(startDate);
    await _db.transaction(() async {
      await _db
          .into(_db.recurringRules)
          .insert(
            RecurringRulesCompanion.insert(
              id: id,
              name: name.trim(),
              type: type,
              amountMinor: amountMinor,
              currencyCode: acct.currencyCode,
              accountId: accountId,
              categoryId: categoryId,
              merchant: Value(
                merchant?.trim().isEmpty ?? true ? null : merchant!.trim(),
              ),
              frequency: frequency.name,
              customDays: Value(
                frequency == Frequency.custom ? customDays : null,
              ),
              startDate: start,
              endDate: Value(endDate == null ? null : startOfDay(endDate)),
              nextDue: start,
              autoPost: Value(autoPost),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await _db.audit('recurring_rule', id, 'create');
    });
    await reconcile();
    return id;
  }

  Future<void> update(
    String id, {
    required String name,
    required int amountMinor,
    required String accountId,
    required String categoryId,
    required Frequency frequency,
    int? customDays,
    required DateTime startDate,
    DateTime? endDate,
    String? merchant,
    bool autoPost = false,
  }) async {
    final r = await (_db.select(
      _db.recurringRules,
    )..where((x) => x.id.equals(id))).getSingle();
    await _validate(
      type: r.type,
      name: name,
      amount: amountMinor,
      accountId: accountId,
      categoryId: categoryId,
      f: frequency,
      customDays: customDays,
      start: startDate,
      end: endDate,
    );
    final acct = await (_db.select(
      _db.accounts,
    )..where((a) => a.id.equals(accountId))).getSingle();
    final start = startOfDay(startDate);
    final scheduleChanged =
        frequency.name != r.frequency ||
        start != r.startDate ||
        (customDays ?? 0) != (r.customDays ?? 0);
    await _db.transaction(() async {
      await (_db.update(
        _db.recurringRules,
      )..where((x) => x.id.equals(id))).write(
        RecurringRulesCompanion(
          name: Value(name.trim()),
          amountMinor: Value(amountMinor),
          accountId: Value(accountId),
          currencyCode: Value(acct.currencyCode),
          categoryId: Value(categoryId),
          merchant: Value(
            merchant?.trim().isEmpty ?? true ? null : merchant!.trim(),
          ),
          frequency: Value(frequency.name),
          customDays: Value(frequency == Frequency.custom ? customDays : null),
          startDate: Value(start),
          endDate: Value(endDate == null ? null : startOfDay(endDate)),
          // Dates already handled are skipped by the unique key, so
          // restarting the series from its start never double-posts.
          nextDue: scheduleChanged ? Value(start) : const Value.absent(),
          autoPost: Value(autoPost),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _db.audit('recurring_rule', id, 'update');
    });
    await reconcile();
  }

  Future<void> setPaused(String id, bool paused) async {
    final r = await (_db.select(
      _db.recurringRules,
    )..where((x) => x.id.equals(id))).getSingle();
    var next = r.nextDue;
    if (!paused) {
      // Resuming does not back-fill the paused period.
      final today = startOfDay(DateTime.now());
      final f = Frequency.parse(r.frequency);
      while (next.isBefore(today)) {
        next = nextOccurrence(
          next,
          f,
          customDays: r.customDays ?? 1,
          anchorDay: r.startDate.day,
        );
      }
    }
    await (_db.update(_db.recurringRules)..where((x) => x.id.equals(id))).write(
      RecurringRulesCompanion(
        isPaused: Value(paused),
        nextDue: Value(next),
        updatedAt: Value(DateTime.now()),
      ),
    );
    await _db.audit('recurring_rule', id, paused ? 'pause' : 'resume');
  }

  /// Handles every due date up to today for every active rule.
  Future<void> reconcile({DateTime? now}) async {
    final today = startOfDay(now ?? DateTime.now());
    final rules = await (_db.select(
      _db.recurringRules,
    )..where((r) => r.isPaused.equals(false))).get();
    for (final r in rules) {
      await _db.transaction(() async {
        var due = r.nextDue;
        final f = Frequency.parse(r.frequency);
        var n = 0;
        while (!due.isAfter(today) && n++ < _maxCatchUp) {
          if (r.endDate != null && due.isAfter(r.endDate!)) break;
          await _handle(r, due);
          due = nextOccurrence(
            due,
            f,
            customDays: r.customDays ?? 1,
            anchorDay: r.startDate.day,
          );
        }
        if (due != r.nextDue) {
          await (_db.update(_db.recurringRules)
                ..where((x) => x.id.equals(r.id)))
              .write(RecurringRulesCompanion(nextDue: Value(due)));
        }
      });
    }
  }

  Future<void> _handle(RecurringRule r, DateTime due) async {
    final exists =
        await (_db.select(_db.recurringOccurrences)
              ..where((o) => o.ruleId.equals(r.id) & o.dueDate.equals(due)))
            .getSingleOrNull();
    if (exists != null) return;
    final occId = newId();
    String status = 'pending';
    String? txId;
    if (r.autoPost) {
      try {
        txId = await _post(r, due);
        status = 'posted';
      } on FinanceException {
        status = 'pending'; // needs attention (e.g. archived account)
      }
    }
    await _db
        .into(_db.recurringOccurrences)
        .insert(
          RecurringOccurrencesCompanion.insert(
            id: occId,
            ruleId: r.id,
            dueDate: due,
            status: status,
            transactionId: Value(txId),
            createdAt: DateTime.now(),
          ),
        );
  }

  Future<String> _post(RecurringRule r, DateTime due) => _tx.add(
    TransactionInput(
      type: r.type,
      amountMinor: r.amountMinor,
      currencyCode: r.currencyCode,
      accountId: r.accountId,
      categoryId: r.categoryId,
      merchant: r.merchant ?? r.name,
      description: r.name,
      occurredAt: _postedAt(due),
    ),
  );

  /// Occurrences are stamped at noon of their due day, but never in the
  /// future: an item due today and posted this morning is dated now, so net
  /// worth and balances agree about what has already happened.
  static DateTime _postedAt(DateTime due) {
    final noon = DateTime(due.year, due.month, due.day, 12);
    final now = DateTime.now();
    return noon.isAfter(now) ? now : noon;
  }

  /// Posts a pending occurrence after the user confirms it.
  Future<void> confirm(String occurrenceId) async {
    await _db.transaction(() async {
      final o = await (_db.select(
        _db.recurringOccurrences,
      )..where((x) => x.id.equals(occurrenceId))).getSingle();
      if (o.status != 'pending') return; // never post twice
      final r = await (_db.select(
        _db.recurringRules,
      )..where((x) => x.id.equals(o.ruleId))).getSingle();
      final txId = await _post(r, o.dueDate);
      await (_db.update(
        _db.recurringOccurrences,
      )..where((x) => x.id.equals(o.id))).write(
        RecurringOccurrencesCompanion(
          status: const Value('posted'),
          transactionId: Value(txId),
        ),
      );
    });
  }

  Future<void> skip(String occurrenceId) =>
      (_db.update(_db.recurringOccurrences)..where(
            (x) => x.id.equals(occurrenceId) & x.status.equals('pending'),
          ))
          .write(const RecurringOccurrencesCompanion(status: Value('skipped')));
}

final recurringServiceProvider = Provider(
  (ref) => RecurringService(
    ref.watch(appDatabaseProvider),
    ref.watch(transactionRepositoryProvider),
  ),
);

final recurringRulesProvider = StreamProvider<List<RecurringRule>>(
  (ref) => ref.watch(recurringServiceProvider).watchRules(),
);

final recurringRuleProvider = StreamProvider.family<RecurringRule?, String>(
  (ref, id) => ref.watch(recurringServiceProvider).watchRule(id),
);

final pendingOccurrencesProvider = StreamProvider<List<RecurringOccurrence>>(
  (ref) =>
      ref.watch(recurringServiceProvider).watchOccurrences(status: 'pending'),
);

final ruleOccurrencesProvider =
    StreamProvider.family<List<RecurringOccurrence>, String>(
      (ref, id) =>
          ref.watch(recurringServiceProvider).watchOccurrences(ruleId: id),
    );
