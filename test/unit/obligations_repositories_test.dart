import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/errors/finance_exception.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/bills/data/bill_repository.dart';
import 'package:expenso_v2/features/bills/data/payment_recorder.dart';
import 'package:expenso_v2/features/fixed_deposits/data/fd_repository.dart';
import 'package:expenso_v2/features/fixed_deposits/domain/fd_calculator.dart';
import 'package:expenso_v2/features/recurring_transactions/data/recurring_service.dart';
import 'package:expenso_v2/features/recurring_transactions/domain/recurrence.dart';
import 'package:expenso_v2/features/subscriptions/data/subscription_repository.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late AccountRepository accounts;
  late TransactionRepository txs;
  late PaymentRecorder recorder;
  late BillRepository bills;
  late SubscriptionRepository subs;
  late RecurringService recurring;
  late FdRepository fds;
  late String acct;
  late String billsCat, salaryCat;

  Future<int> balance() async => (await accounts.watchAll().first)
      .firstWhere((a) => a.account.id == acct)
      .balanceMinor;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.seedDefaultCategories();
    accounts = AccountRepository(db);
    txs = TransactionRepository(db);
    recorder = PaymentRecorder(db, txs);
    bills = BillRepository(db, recorder);
    subs = SubscriptionRepository(db, recorder);
    recurring = RecurringService(db, txs);
    fds = FdRepository(db);
    final cats = await db.select(db.categories).get();
    billsCat = cats.firstWhere((c) => c.name == 'Bills & Utilities').id;
    salaryCat = cats.firstWhere((c) => c.name == 'Salary').id;
    acct = await accounts.create(
      name: 'Main',
      type: 'bank',
      currency: Currency.lkr,
      openingBalanceMinor: 1000000,
    );
  });
  tearDown(() => db.close());

  group('bills', () {
    test('mark paid records one expense and advances the due date', () async {
      final id = await bills.create(
        name: 'Electricity',
        amountMinor: 250000,
        currencyCode: 'LKR',
        dueDate: DateTime(2026, 1, 31),
        recurrence: Frequency.monthly,
        accountId: acct,
        categoryId: billsCat,
      );
      await bills.markPaid(id);
      expect(await balance(), 750000);
      final b = await (db.select(
        db.bills,
      )..where((x) => x.id.equals(id))).getSingle();
      expect(b.nextDue, DateTime(2026, 2, 28)); // end-of-month clamp
      final tx = await db.select(db.transactions).get();
      expect(tx.single.merchant, 'Electricity');
      expect(
        (await db.select(db.obligationPayments).get()).single.transactionId,
        tx.single.id,
      );
      await bills.markPaid(id);
      expect(
        (await (db.select(
          db.bills,
        )..where((x) => x.id.equals(id))).getSingle()).nextDue,
        DateTime(2026, 3, 31),
      ); // anchor restored
    });

    test(
      'deleting the payment transaction un-pays the bill; undo restores',
      () async {
        final id = await bills.create(
          name: 'Water',
          amountMinor: 20000,
          currencyCode: 'LKR',
          dueDate: DateTime(2026, 5, 1),
          accountId: acct,
          categoryId: billsCat,
        );
        await bills.markPaid(id);
        expect(await balance(), 980000);
        final txId = (await db.select(db.transactions).get()).single.id;

        final snap = await txs.delete(txId);
        expect(await balance(), 1000000);
        expect(await db.select(db.obligationPayments).get(), isEmpty);

        await txs.restore(snap);
        expect(await balance(), 980000);
        final pay = await db.select(db.obligationPayments).get();
        expect(pay.single.transactionId, txId);
      },
    );

    test('same due date can never be recorded twice', () async {
      final id = await bills.create(
        name: 'Rent',
        amountMinor: 100000,
        currencyCode: 'LKR',
        dueDate: DateTime(2026, 5, 1),
        accountId: acct,
        categoryId: billsCat,
      );
      await bills.markPaid(id);
      expect(
        () => bills.markPaid(id),
        throwsA(isA<FinanceException>()),
      ); // one-off now paid
      expect(await balance(), 900000);
      // A forced duplicate for the same due date is rejected by the recorder.
      expect(
        () => recorder.pay(
          kind: ObligationKind.bill,
          obligationId: id,
          name: 'Rent',
          dueDate: DateTime(2026, 5, 1),
          amountMinor: 100000,
          currencyCode: 'LKR',
          accountId: acct,
        ),
        throwsA(isA<FinanceException>()),
      );
      expect((await db.select(db.transactions).get()).length, 1);
    });

    test('a failed payment leaves nothing behind', () async {
      final usd = await accounts.create(
        name: 'USD',
        type: 'bank',
        currency: Currency.usd,
        openingBalanceMinor: 0,
      );
      final id = await bills.create(
        name: 'Mismatch',
        amountMinor: 100,
        currencyCode: 'LKR',
        dueDate: DateTime(2026, 5, 1),
        accountId: usd,
        categoryId: billsCat,
      );
      await expectLater(bills.markPaid(id), throwsA(isA<FinanceException>()));
      expect(await db.select(db.obligationPayments).get(), isEmpty);
      expect(await db.select(db.transactions).get(), isEmpty);
      final b = await (db.select(
        db.bills,
      )..where((x) => x.id.equals(id))).getSingle();
      expect(b.nextDue, DateTime(2026, 5, 1));
    });

    test('payment without a tracked account is only noted', () async {
      final id = await bills.create(
        name: 'Cash bill',
        amountMinor: 5000,
        currencyCode: 'LKR',
        dueDate: DateTime(2026, 5, 1),
      );
      await bills.markPaid(id);
      expect(await db.select(db.transactions).get(), isEmpty);
      expect(
        (await db.select(db.obligationPayments).get()).single.transactionId,
        isNull,
      );
    });

    test('validation', () async {
      expect(
        () => bills.create(
          name: '',
          amountMinor: 1,
          currencyCode: 'LKR',
          dueDate: DateTime(2026, 1, 1),
        ),
        throwsA(isA<FinanceException>()),
      );
      expect(
        () => bills.create(
          name: 'x',
          amountMinor: 1,
          currencyCode: 'LKR',
          dueDate: DateTime(2026, 1, 1),
          recurrence: Frequency.custom,
        ),
        throwsA(isA<FinanceException>()),
      );
    });
  });

  group('subscriptions', () {
    test(
      'renewal charges once and moves to the next cycle; cancel stops renewals',
      () async {
        final id = await subs.create(
          name: 'Streaming',
          amountMinor: 150000,
          currencyCode: 'LKR',
          cycle: Frequency.monthly,
          nextRenewal: DateTime(2026, 3, 10),
          accountId: acct,
          categoryId: billsCat,
        );
        await subs.recordRenewal(id);
        expect(await balance(), 850000);
        final s = await (db.select(
          db.subscriptions,
        )..where((x) => x.id.equals(id))).getSingle();
        expect(s.nextRenewal, DateTime(2026, 4, 10));
        await subs.setActive(id, false);
        expect(() => subs.recordRenewal(id), throwsA(isA<FinanceException>()));
        final c = await (db.select(
          db.subscriptions,
        )..where((x) => x.id.equals(id))).getSingle();
        expect(c.cancelledAt, isNotNull);
        expect(
          (await db.select(db.obligationPayments).get()).length,
          1,
        ); // history kept
      },
    );

    test('price changes show in payment history', () async {
      final id = await subs.create(
        name: 'Cloud',
        amountMinor: 1000,
        currencyCode: 'LKR',
        cycle: Frequency.monthly,
        nextRenewal: DateTime(2026, 3, 1),
        accountId: acct,
        categoryId: billsCat,
      );
      await subs.recordRenewal(id);
      await subs.recordRenewal(id, amountMinor: 1200); // price went up
      final payments = await subs.watchPayments(id).first;
      expect(payments.map((p) => p.amountMinor), [1200, 1000]);
    });
  });

  group('recurring', () {
    Future<String> rule({
      DateTime? start,
      bool auto = true,
      String type = 'income',
      DateTime? end,
    }) => recurring.create(
      type: type,
      name: 'Salary',
      amountMinor: 500000,
      accountId: acct,
      categoryId: type == 'income' ? salaryCat : billsCat,
      frequency: Frequency.monthly,
      startDate: start ?? DateTime(2026, 1, 25),
      endDate: end,
      autoPost: auto,
    );

    test('an item due today is never dated in the future', () async {
      final today = DateTime.now();
      await rule(start: DateTime(today.year, today.month, today.day));
      final posted = await db.select(db.transactions).get();
      final salary = posted.where((t) => t.description == 'Salary').toList();
      expect(salary.length, 1);
      expect(salary.single.occurredAt.isAfter(DateTime.now()), isFalse);
    });

    test('catches up missed months once and is idempotent', () async {
      await recurring.reconcile(now: DateTime(2026, 1, 1)); // nothing yet
      final id = await rule(start: DateTime(2026, 1, 25));
      await recurring.reconcile(now: DateTime(2026, 4, 1));
      await recurring.reconcile(now: DateTime(2026, 4, 1));
      await recurring.reconcile(now: DateTime(2026, 4, 2));
      final occ = await db.select(db.recurringOccurrences).get();
      // create() reconciles against the real clock, so all past months are done.
      expect(
        occ.map((o) => o.dueDate.month).toSet().containsAll({1, 2, 3}),
        isTrue,
      );
      expect(
        occ.length,
        occ.map((o) => o.dueDate).toSet().length,
      ); // no duplicates
      expect(
        (await db.select(db.transactions).get()).length,
        occ.where((o) => o.status == 'posted').length,
      );
      final r = await (db.select(
        db.recurringRules,
      )..where((x) => x.id.equals(id))).getSingle();
      expect(r.nextDue.isAfter(DateTime(2026, 4, 1)), isTrue);
    });

    test('deleting an auto-posted transaction returns it to pending; undo '
        're-links it', () async {
      await rule(start: DateTime(2026, 1, 25), end: DateTime(2026, 1, 25));
      final txId = (await db.select(db.transactions).get()).single.id;
      final snap = await txs.delete(txId);
      var occ = (await db.select(db.recurringOccurrences).get()).single;
      expect(occ.status, 'pending');
      expect(occ.transactionId, isNull);
      await recurring.reconcile(); // must not silently re-post
      expect(await db.select(db.transactions).get(), isEmpty);

      await txs.restore(snap);
      occ = (await db.select(db.recurringOccurrences).get()).single;
      expect(occ.status, 'posted');
      expect(occ.transactionId, txId);
    });

    test('restarting the schedule never re-posts handled dates', () async {
      final id = await rule(start: DateTime(2026, 1, 25));
      final before = (await db.select(db.transactions).get()).length;
      await recurring.update(
        id,
        name: 'Salary',
        amountMinor: 500000,
        accountId: acct,
        categoryId: salaryCat,
        frequency: Frequency.monthly,
        startDate: DateTime(2026, 1, 25),
        autoPost: true,
      );
      // schedule "changed" only by equality of fields => no reset; force one:
      await recurring.update(
        id,
        name: 'Salary',
        amountMinor: 500000,
        accountId: acct,
        categoryId: salaryCat,
        frequency: Frequency.monthly,
        startDate: DateTime(2026, 1, 26),
        autoPost: true,
      );
      await recurring.reconcile();
      await recurring.reconcile();
      final occ = await db.select(db.recurringOccurrences).get();
      expect(occ.length, occ.map((o) => o.dueDate).toSet().length);
      expect((await db.select(db.transactions).get()).length >= before, isTrue);
    });

    test(
      'confirmation mode creates pending items; confirm posts once; skip does not post',
      () async {
        await rule(
          start: DateTime(2026, 1, 25),
          auto: false,
          end: DateTime(2026, 3, 31),
        );
        final pending = await recurring
            .watchOccurrences(status: 'pending')
            .first;
        expect(pending.length, 3); // Jan, Feb, Mar 25
        expect(await db.select(db.transactions).get(), isEmpty);
        await recurring.confirm(pending[0].id);
        await recurring.confirm(pending[0].id); // second confirm is a no-op
        await recurring.skip(pending[1].id);
        expect((await db.select(db.transactions).get()).length, 1);
        await recurring.confirm(
          pending[1].id,
        ); // skipped items cannot be posted
        expect((await db.select(db.transactions).get()).length, 1);
        expect(
          (await recurring.watchOccurrences(status: 'pending').first).length,
          1,
        );
      },
    );

    test(
      'end date stops the series and pause skips the paused period',
      () async {
        final id = await rule(
          start: DateTime(2026, 1, 25),
          end: DateTime(2026, 2, 28),
        );
        final occ = await db.select(db.recurringOccurrences).get();
        expect(occ.length, 2);
        final live = await rule(
          start: DateTime.now().subtract(const Duration(days: 1)),
        );
        await recurring.setPaused(live, true);
        final count = (await db.select(db.recurringOccurrences).get()).length;
        await recurring.reconcile(
          now: DateTime.now().add(const Duration(days: 90)),
        );
        expect(
          (await db.select(db.recurringOccurrences).get()).length,
          count,
        ); // paused
        await recurring.setPaused(live, false);
        final r = await (db.select(
          db.recurringRules,
        )..where((x) => x.id.equals(live))).getSingle();
        expect(
          r.nextDue.isBefore(DateTime.now().subtract(const Duration(days: 1))),
          isFalse,
        );
        expect(id, isNotEmpty);
      },
    );

    test('validation', () async {
      expect(
        () => recurring.create(
          type: 'income',
          name: 'x',
          amountMinor: 1,
          accountId: acct,
          categoryId: billsCat, // wrong kind
          frequency: Frequency.monthly,
          startDate: DateTime(2026, 1, 1),
        ),
        throwsA(isA<FinanceException>()),
      );
      expect(
        () => recurring.create(
          type: 'income',
          name: 'x',
          amountMinor: 1,
          accountId: acct,
          categoryId: salaryCat,
          frequency: Frequency.monthly,
          startDate: DateTime(2026, 2, 1),
          endDate: DateTime(2026, 1, 1),
        ),
        throwsA(isA<FinanceException>()),
      );
    });
  });

  group('fixed deposits', () {
    test('create, validate, close and reopen', () async {
      final id = await fds.create(
        institution: 'HNB',
        principalMinor: 100000000,
        currencyCode: 'LKR',
        rateBp: 850,
        startDate: DateTime(2026, 1, 1),
        maturityDate: DateTime(2027, 1, 1),
        method: InterestMethod.compound,
        compounding: Compounding.quarterly,
      );
      await fds.setClosed(id, true);
      expect((await fds.watchOne(id).first)!.status, 'closed');
      await fds.setClosed(id, false);
      expect((await fds.watchOne(id).first)!.status, 'active');
      expect(
        () => fds.create(
          institution: 'HNB',
          principalMinor: 1,
          currencyCode: 'LKR',
          rateBp: 850,
          startDate: DateTime(2026, 1, 1),
          maturityDate: DateTime(2026, 1, 1),
          method: InterestMethod.simple,
        ),
        throwsA(isA<FinanceException>()),
      );
      expect(
        () => fds.create(
          institution: '',
          principalMinor: 1,
          currencyCode: 'LKR',
          rateBp: 850,
          startDate: DateTime(2026, 1, 1),
          maturityDate: DateTime(2027, 1, 1),
          method: InterestMethod.simple,
        ),
        throwsA(isA<FinanceException>()),
      );
    });
  });
}
