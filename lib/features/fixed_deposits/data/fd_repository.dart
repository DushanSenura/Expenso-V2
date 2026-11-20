import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/audit.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/errors/finance_exception.dart';
import '../../../core/utils/ids.dart';
import '../../dashboard/domain/dashboard_calculations.dart';
import '../domain/fd_calculator.dart';

class FdRepository {
  FdRepository(this._db);
  final AppDatabase _db;

  Stream<List<FixedDeposit>> watchAll() =>
      (_db.select(_db.fixedDeposits)..orderBy([
            (f) => OrderingTerm.asc(f.status),
            (f) => OrderingTerm.asc(f.maturityDate),
          ]))
          .watch();

  Stream<FixedDeposit?> watchOne(String id) => (_db.select(
    _db.fixedDeposits,
  )..where((f) => f.id.equals(id))).watchSingleOrNull();

  void _validate(
    String institution,
    int principal,
    int rateBp,
    DateTime start,
    DateTime maturity,
  ) {
    if (institution.trim().isEmpty) {
      throw const FinanceException('Enter the bank or institution.');
    }
    if (principal <= 0) {
      throw const FinanceException('The principal must be greater than zero.');
    }
    if (rateBp <= 0 || rateBp > 10000) {
      throw const FinanceException('Enter an annual rate between 0 and 100%.');
    }
    if (!startOfDay(maturity).isAfter(startOfDay(start))) {
      throw const FinanceException(
        'The maturity date must be after the start date.',
      );
    }
  }

  Future<String> create({
    required String institution,
    String? referenceNo,
    required int principalMinor,
    required String currencyCode,
    required int rateBp,
    required DateTime startDate,
    required DateTime maturityDate,
    required InterestMethod method,
    Compounding compounding = Compounding.annual,
    String payout = 'atMaturity',
    int reminderDays = 7,
    String? notes,
  }) async {
    _validate(institution, principalMinor, rateBp, startDate, maturityDate);
    final id = newId();
    final now = DateTime.now();
    await _db.transaction(() async {
      await _db
          .into(_db.fixedDeposits)
          .insert(
            FixedDepositsCompanion.insert(
              id: id,
              institution: institution.trim(),
              referenceNo: Value(_clean(referenceNo)),
              principalMinor: principalMinor,
              currencyCode: currencyCode,
              rateBp: rateBp,
              startDate: startOfDay(startDate),
              maturityDate: startOfDay(maturityDate),
              method: method.name,
              compounding: Value(compounding.name),
              payout: Value(payout),
              reminderDays: Value(reminderDays),
              notes: Value(_clean(notes)),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await _db.audit('fixed_deposit', id, 'create');
    });
    return id;
  }

  Future<void> update(
    String id, {
    required String institution,
    String? referenceNo,
    required int principalMinor,
    required int rateBp,
    required DateTime startDate,
    required DateTime maturityDate,
    required InterestMethod method,
    Compounding compounding = Compounding.annual,
    String payout = 'atMaturity',
    int reminderDays = 7,
    String? notes,
  }) async {
    _validate(institution, principalMinor, rateBp, startDate, maturityDate);
    await _db.transaction(() async {
      await (_db.update(
        _db.fixedDeposits,
      )..where((f) => f.id.equals(id))).write(
        FixedDepositsCompanion(
          institution: Value(institution.trim()),
          referenceNo: Value(_clean(referenceNo)),
          principalMinor: Value(principalMinor),
          rateBp: Value(rateBp),
          startDate: Value(startOfDay(startDate)),
          maturityDate: Value(startOfDay(maturityDate)),
          method: Value(method.name),
          compounding: Value(compounding.name),
          payout: Value(payout),
          reminderDays: Value(reminderDays),
          notes: Value(_clean(notes)),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _db.audit('fixed_deposit', id, 'update');
    });
  }

  Future<void> setClosed(String id, bool closed) async {
    await (_db.update(_db.fixedDeposits)..where((f) => f.id.equals(id))).write(
      FixedDepositsCompanion(
        status: Value(closed ? 'closed' : 'active'),
        closedAt: Value(closed ? DateTime.now() : null),
        updatedAt: Value(DateTime.now()),
      ),
    );
    await _db.audit('fixed_deposit', id, closed ? 'close' : 'reopen');
  }

  String? _clean(String? s) =>
      (s == null || s.trim().isEmpty) ? null : s.trim();
}

final fdRepositoryProvider = Provider(
  (ref) => FdRepository(ref.watch(appDatabaseProvider)),
);

final fixedDepositsProvider = StreamProvider<List<FixedDeposit>>(
  (ref) => ref.watch(fdRepositoryProvider).watchAll(),
);

final fixedDepositProvider = StreamProvider.family<FixedDeposit?, String>(
  (ref, id) => ref.watch(fdRepositoryProvider).watchOne(id),
);
