import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/database/integrity.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart' hide isNotNull;

void main() {
  late AppDatabase db;
  late DatabaseIntegrity integrity;
  late String acct;
  final now = DateTime(2026, 3, 10, 12);

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.seedDefaultCategories();
    acct = await AccountRepository(db).create(
      name: 'Wallet',
      type: 'cash',
      currency: Currency.lkr,
      openingBalanceMinor: 100000,
    );
    integrity = DatabaseIntegrity(db);
  });
  tearDown(() => db.close());

  Future<void> rawTx(
    String id, {
    String type = 'expense',
    int amount = 1000,
    String? to,
    String currency = 'LKR',
    String? merchant,
  }) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          id: id,
          type: type,
          amountMinor: amount,
          currencyCode: currency,
          accountId: acct,
          toAccountId: Value(to),
          merchant: Value(merchant),
          occurredAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );

  Set<String> codes(IntegrityReport r) => r.issues.map((i) => i.code).toSet();

  test('a database written through the app is healthy', () async {
    final repo = TransactionRepository(db);
    final cat = (await db.select(db.categories).get()).first.id;
    for (var i = 0; i < 20; i++) {
      await repo.add(
        TransactionInput(
          type: 'expense',
          amountMinor: 1000 + i,
          currencyCode: 'LKR',
          accountId: acct,
          categoryId: cat,
          merchant: 'Shop ${i % 3}',
          occurredAt: now,
        ),
      );
    }
    final r = await integrity.check();
    expect(r.healthy, isTrue, reason: r.issues.map((i) => i.code).join(','));
    expect(r.hasCritical, isFalse);
  });

  test('finds dangling bill payments', () async {
    await db
        .into(db.obligationPayments)
        .insert(
          ObligationPaymentsCompanion.insert(
            id: 'p1',
            kind: 'bill',
            obligationId: 'b1',
            dueDate: now,
            amountMinor: 500,
            currencyCode: 'LKR',
            transactionId: const Value('gone'),
            paidAt: now,
          ),
        );
    final r = await integrity.check();
    expect(codes(r), contains('payment_without_transaction'));
    expect(r.canRepair, isTrue);
    expect(r.hasCritical, isFalse);
  });

  test('repair fixes dangling payments and is audited once', () async {
    await db
        .into(db.obligationPayments)
        .insert(
          ObligationPaymentsCompanion.insert(
            id: 'p1',
            kind: 'bill',
            obligationId: 'b1',
            dueDate: now,
            amountMinor: 500,
            currencyCode: 'LKR',
            transactionId: const Value('gone'),
            paidAt: now,
          ),
        );
    final auditsBefore = (await db.select(db.auditLogs).get()).length;
    final n = await integrity.repair();
    expect(n, greaterThanOrEqualTo(1));
    expect(codes(await integrity.check()), isEmpty);
    expect(await db.select(db.obligationPayments).get(), isEmpty);
    final audits = await db.select(db.auditLogs).get();
    expect(audits.length, auditsBefore + 1);
    expect(audits.last.entityType, 'database');
    expect(audits.last.action, 'repair');
  });

  test('missing merchants are info-level and repairable', () async {
    await rawTx('m1', merchant: 'Corner Shop');
    final r = await integrity.check();
    final issue = r.issues.singleWhere(
      (i) => i.code == 'merchant_not_in_directory',
    );
    expect(issue.severity, IssueSeverity.info);
    expect(issue.repairable, isTrue);
    await integrity.repair();
    expect(codes(await integrity.check()), isEmpty);
    expect((await db.select(db.merchants).get()).single.name, 'Corner Shop');
  });

  test('reports (but never auto-fixes) data it cannot explain', () async {
    await rawTx('t1', type: 'transfer'); // no destination
    await rawTx('t3', currency: 'USD'); // account is LKR
    await rawTx('t4', amount: 1000);
    await db
        .into(db.transactionSplits)
        .insert(
          TransactionSplitsCompanion.insert(
            id: 's1',
            transactionId: 't4',
            categoryId: (await db.select(db.categories).get()).first.id,
            amountMinor: 400, // 400 != 1000
          ),
        );
    final r = await integrity.check();
    expect(
      codes(r),
      containsAll([
        'transfer_without_destination',
        'currency_mismatch',
        'split_total_mismatch',
      ]),
    );
    expect(r.hasCritical, isTrue);
    expect(r.issues.where((i) => i.repairable), isEmpty);
    // Repair must leave every one of these records alone.
    await integrity.repair();
    expect((await db.select(db.transactions).get()).length, 3);
    expect(codes(await integrity.check()), contains('split_total_mismatch'));
  });

  test('foreign-key damage is critical', () async {
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await rawTx('f1', type: 'transfer', to: 'no-such-account');
    final r = await integrity.check();
    expect(codes(r), contains('foreign_keys'));
    expect(r.hasCritical, isTrue);
  });

  test('the report carries counts, never record contents', () async {
    await rawTx('c1', merchant: 'Private Clinic', type: 'transfer');
    final text = (await integrity.check()).issues
        .map((i) => '${i.title} ${i.advice}')
        .join(' ');
    expect(text, isNot(contains('Private Clinic')));
  });
}
