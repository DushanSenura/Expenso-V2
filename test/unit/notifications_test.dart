import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/bills/data/bill_repository.dart';
import 'package:expenso_v2/features/bills/data/payment_recorder.dart';
import 'package:expenso_v2/features/budgets/data/budget_repository.dart';
import 'package:expenso_v2/features/budgets/domain/budget_calculations.dart';
import 'package:expenso_v2/features/notifications/data/notification_gateway.dart';
import 'package:expenso_v2/features/notifications/data/notification_service.dart';
import 'package:expenso_v2/features/notifications/domain/notification_planner.dart';
import 'package:expenso_v2/features/recurring_transactions/domain/recurrence.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime(2026, 1, 1);

// The weekly review has its own tests; keep it out of the service counts.
const noWeekly = NotificationPrefs(enabled: {NotifKind.weekly: false});

Bill bill(String id, DateTime due, {int lead = 3, bool archived = false}) =>
    Bill(
      id: id,
      name: 'Power',
      amountMinor: 350000,
      currencyCode: 'LKR',
      recurrence: 'monthly',
      anchorDay: due.day,
      nextDue: due,
      reminderDays: lead,
      isArchived: archived,
      createdAt: t0,
      updatedAt: t0,
    );

List<PlannedNotification> plan(
  DateTime now, {
  NotificationPrefs prefs = const NotificationPrefs(),
  List<Bill> bills = const [],
  List<Subscription> subs = const [],
  List<FixedDeposit> fds = const [],
  List<GoalNote> goals = const [],
  List<BudgetNote> budgets = const [],
  List<PendingOccurrenceNote> pending = const [],
}) => planNotifications(
  now: now,
  prefs: prefs,
  currencyCode: 'LKR',
  bills: bills,
  subscriptions: subs,
  deposits: fds,
  goals: goals,
  budgets: budgets,
  pending: pending,
);

void main() {
  final now = DateTime(2026, 3, 10, 12);

  group('planner', () {
    test(
      'bill reminder fires lead days before at the reminder time; overdue the day after',
      () {
        final p = plan(now, bills: [bill('b', DateTime(2026, 3, 20))]);
        final r = p.firstWhere((n) => n.dedupeKey.startsWith('bill:'));
        expect(r.fireAt, DateTime(2026, 3, 17, 9, 0));
        expect(r.route, '/bills/b');
        expect(r.title, contains('Power'));
        final o = p.firstWhere((n) => n.dedupeKey.startsWith('bill-overdue:'));
        expect(o.fireAt, DateTime(2026, 3, 21, 9, 0));
      },
    );
    test(
      'past-due bills only get the overdue notice; archived and paid ones none',
      () {
        final late = plan(now, bills: [bill('b', DateTime(2026, 3, 1))]);
        expect(late.where((n) => n.dedupeKey.startsWith('bill:')), isEmpty);
        expect(
          late.where((n) => n.dedupeKey.startsWith('bill-overdue:')).length,
          1,
        );
        expect(
          plan(
            now,
            bills: [bill('b', DateTime(2026, 3, 20), archived: true)],
          ).where((n) => n.kind == NotifKind.bill),
          isEmpty,
        );
      },
    );
    test('subscriptions, deposits and goal deadlines', () {
      final p = plan(
        now,
        prefs: const NotificationPrefs(leadDays: 5),
        subs: [
          Subscription(
            id: 's',
            name: 'TV',
            amountMinor: 1000,
            currencyCode: 'LKR',
            cycle: 'monthly',
            anchorDay: 15,
            nextRenewal: DateTime(2026, 3, 15),
            reminderDays: 2,
            isActive: true,
            createdAt: t0,
            updatedAt: t0,
          ),
          Subscription(
            id: 'x',
            name: 'Cancelled',
            amountMinor: 1,
            currencyCode: 'LKR',
            cycle: 'monthly',
            anchorDay: 15,
            nextRenewal: DateTime(2026, 3, 15),
            reminderDays: 2,
            isActive: false,
            createdAt: t0,
            updatedAt: t0,
          ),
        ],
        fds: [
          FixedDeposit(
            id: 'f',
            institution: 'HNB',
            principalMinor: 5000000,
            currencyCode: 'LKR',
            rateBp: 800,
            startDate: t0,
            maturityDate: DateTime(2026, 4, 1),
            method: 'simple',
            compounding: 'annual',
            payout: 'atMaturity',
            reminderDays: 7,
            status: 'active',
            createdAt: t0,
            updatedAt: t0,
          ),
        ],
        goals: [
          GoalNote(
            id: 'g',
            name: 'Laptop',
            saved: 10,
            target: 100,
            deadline: DateTime(2026, 3, 30),
          ),
        ],
      );
      expect(
        p.firstWhere((n) => n.dedupeKey.startsWith('sub:')).fireAt,
        DateTime(2026, 3, 13, 9),
      );
      expect(p.where((n) => n.title.contains('Cancelled')), isEmpty);
      expect(
        p.firstWhere((n) => n.dedupeKey == 'fd:f').fireAt,
        DateTime(2026, 3, 25, 9),
      );
      expect(
        p.firstWhere((n) => n.dedupeKey.startsWith('goal:')).fireAt,
        DateTime(2026, 3, 25, 9),
      );
    });
    test('categories can be switched off', () {
      final p = plan(
        now,
        prefs: const NotificationPrefs(
          enabled: {NotifKind.bill: false, NotifKind.weekly: false},
        ),
        bills: [bill('b', DateTime(2026, 3, 20))],
      );
      expect(p.where((n) => n.kind == NotifKind.bill), isEmpty);
      expect(p.where((n) => n.kind == NotifKind.weekly), isEmpty);
    });
    test(
      'budget alerts are state based, per level and period; disabled alerts are silent',
      () {
        BudgetNote b(double r, {bool alerts = true}) => BudgetNote(
          id: 'b',
          name: 'Food',
          windowStart: DateTime(2026, 3, 1),
          ratio: r,
          alertsEnabled: alerts,
        );
        expect(
          plan(now, budgets: [b(0.5)]).where((n) => n.kind == NotifKind.budget),
          isEmpty,
        );
        final caution = plan(
          now,
          budgets: [b(0.75)],
        ).firstWhere((n) => n.kind == NotifKind.budget);
        expect(caution.dedupeKey, 'budget:b:2026-03-01:caution');
        expect(caution.stateBased, isTrue);
        expect(
          plan(
            now,
            budgets: [b(0.95)],
          ).firstWhere((n) => n.kind == NotifKind.budget).dedupeKey,
          endsWith(':critical'),
        );
        expect(
          plan(
            now,
            budgets: [b(1.2)],
          ).firstWhere((n) => n.kind == NotifKind.budget).title,
          contains('exceeded'),
        );
        expect(
          plan(
            now,
            budgets: [b(1.2, alerts: false)],
          ).where((n) => n.kind == NotifKind.budget),
          isEmpty,
        );
      },
    );
    test('only the highest milestone is raised', () {
      final p = plan(
        now,
        goals: const [
          GoalNote(
            id: 'g',
            name: 'Car',
            saved: 80,
            target: 100,
            deadline: null,
          ),
        ],
      );
      final m = p.where((n) => n.kind == NotifKind.milestone).toList();
      expect(m.length, 1);
      expect(m.single.dedupeKey, 'milestone:g:75');
      expect(
        plan(
          now,
          goals: const [
            GoalNote(
              id: 'g',
              name: 'Car',
              saved: 100,
              target: 100,
              deadline: null,
            ),
          ],
        ).firstWhere((n) => n.kind == NotifKind.milestone).title,
        contains('reached'),
      );
    });
    test('weekly review has a due slot and a next slot, one per week', () {
      // 2026-03-10 is a Tuesday; default slot is Sunday 18:00.
      final p = plan(now).where((n) => n.kind == NotifKind.weekly).toList();
      expect(p.length, 2);
      expect(p.first.fireAt, DateTime(2026, 3, 8, 18));
      expect(p.last.fireAt, DateTime(2026, 3, 15, 18));
      expect(p.first.dedupeKey, isNot(p.last.dedupeKey));
    });
    test(
      'quiet hours move reminders to the end of the window, including past midnight',
      () {
        const q = NotificationPrefs(
          quietOn: true,
          quietStartMin: 22 * 60,
          quietEndMin: 7 * 60,
        );
        expect(
          applyQuietHours(DateTime(2026, 3, 10, 12), q),
          DateTime(2026, 3, 10, 12),
        );
        expect(
          applyQuietHours(DateTime(2026, 3, 10, 23), q),
          DateTime(2026, 3, 11, 7),
        );
        expect(
          applyQuietHours(DateTime(2026, 3, 10, 5), q),
          DateTime(2026, 3, 10, 7),
        );
        const day = NotificationPrefs(
          quietOn: true,
          quietStartMin: 13 * 60,
          quietEndMin: 15 * 60,
        );
        expect(
          applyQuietHours(DateTime(2026, 3, 10, 14), day),
          DateTime(2026, 3, 10, 15),
        );
        expect(
          applyQuietHours(DateTime(2026, 3, 10, 23), const NotificationPrefs()),
          DateTime(2026, 3, 10, 23),
        );
      },
    );
    test('ids are stable, positive and distinct', () {
      expect(
        notificationIdFor('bill:a:2026-03-20'),
        notificationIdFor('bill:a:2026-03-20'),
      );
      expect(
        notificationIdFor('bill:a:2026-03-20'),
        isNot(notificationIdFor('bill:b:2026-03-20')),
      );
      expect(notificationIdFor('x'), greaterThan(0));
    });
  });

  group('service', () {
    late AppDatabase db;
    late RecordingNotificationGateway gateway;
    late NotificationService service;
    late BillRepository bills;
    late String acct;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.seedDefaultCategories();
      gateway = RecordingNotificationGateway();
      service = NotificationService(db, gateway);
      final txs = TransactionRepository(db);
      bills = BillRepository(db, PaymentRecorder(db, txs));
      acct = await AccountRepository(db).create(
        name: 'Main',
        type: 'bank',
        currency: Currency.lkr,
        openingBalanceMinor: 0,
      );
    });
    tearDown(() => db.close());

    Future<SyncResult> sync(
      DateTime at, {
      bool system = true,
      NotificationPrefs prefs = noWeekly,
    }) => service.sync(
      prefs: prefs,
      systemEnabled: system,
      currencyCode: 'LKR',
      now: at,
    );

    test(
      'due reminders become one in-app entry each, however often sync runs',
      () async {
        await bills.create(
          name: 'Power',
          amountMinor: 350000,
          currencyCode: 'LKR',
          dueDate: DateTime(2026, 3, 20),
          reminderDays: 3,
        );
        final before = await sync(DateTime(2026, 3, 16, 12));
        expect(before.created, 0); // reminder is at Mar 17 09:00
        expect(before.scheduled, greaterThan(0));
        final due = await sync(DateTime(2026, 3, 17, 10));
        expect(due.created, 1);
        expect((await sync(DateTime(2026, 3, 17, 11))).created, 0);
        expect((await sync(DateTime(2026, 3, 17, 12))).created, 0);
        final rows = await db.select(db.appNotifications).get();
        expect(rows.single.dedupeKey, startsWith('bill:'));
        expect(rows.single.route, startsWith('/bills/'));
      },
    );

    test(
      'future reminders are scheduled with the OS and rescheduled without duplicates',
      () async {
        await bills.create(
          name: 'Power',
          amountMinor: 350000,
          currencyCode: 'LKR',
          dueDate: DateTime(2026, 3, 20),
          reminderDays: 3,
        );
        await sync(DateTime(2026, 3, 10, 12));
        final first = gateway.scheduled.map((s) => s.id).toList();
        expect(first.toSet().length, first.length);
        await sync(DateTime(2026, 3, 10, 13));
        expect(
          gateway.scheduled.map((s) => s.id).toList(),
          first,
        ); // same set, cancelled and re-added
        expect(gateway.cancelled, 2);
        // System notifications off: nothing is scheduled but the pending OS ones are cleared.
        await sync(DateTime(2026, 3, 10, 14), system: false);
        expect(gateway.scheduled, isEmpty);
      },
    );

    test(
      'quiet hours shift scheduled times; the in-app entry is unaffected',
      () async {
        await bills.create(
          name: 'Power',
          amountMinor: 350000,
          currencyCode: 'LKR',
          dueDate: DateTime(2026, 3, 20),
          reminderDays: 3,
        );
        const prefs = NotificationPrefs(hour: 23, minute: 0, quietOn: true);
        await sync(DateTime(2026, 3, 10, 12), prefs: prefs);
        final reminder = gateway.scheduled.firstWhere(
          (s) => s.title.contains('Power') && !s.title.contains('Overdue'),
        );
        expect(
          reminder.at,
          DateTime(2026, 3, 18, 7),
        ); // 23:00 on Mar 17 moved to 07:00 next morning
      },
    );

    test(
      'stale due reminders are ignored; state alerts also raise a system notification once',
      () async {
        await bills.create(
          name: 'Old',
          amountMinor: 1000,
          currencyCode: 'LKR',
          dueDate: DateTime(2026, 1, 10),
        );
        final r = await sync(DateTime(2026, 3, 10, 12));
        expect(
          r.created,
          0,
        ); // overdue notice was due on Jan 11: too old to surface

        final budgets = BudgetRepository(db);
        final cat = (await db.select(db.categories).get())
            .firstWhere((c) => c.name == 'Groceries')
            .id;
        await budgets.create(
          name: 'Food',
          limitMinor: 10000,
          currencyCode: 'LKR',
          period: BudgetPeriod.monthly,
          categoryId: cat,
        );
        final now = DateTime.now();
        await TransactionRepository(db).add(
          TransactionInput(
            type: 'expense',
            amountMinor: 9500,
            currencyCode: 'LKR',
            accountId: acct,
            categoryId: cat,
            occurredAt: DateTime(now.year, now.month, now.day),
          ),
        );
        final first = await service.sync(
          prefs: noWeekly,
          systemEnabled: true,
          currencyCode: 'LKR',
        );
        expect(first.created, greaterThanOrEqualTo(1));
        expect(gateway.shown.where((s) => s.title.contains('Food')).length, 1);
        await service.sync(
          prefs: noWeekly,
          systemEnabled: true,
          currencyCode: 'LKR',
        );
        expect(
          gateway.shown.where((s) => s.title.contains('Food')).length,
          1,
        ); // not repeated
      },
    );

    test('unread count, mark read and prune', () async {
      await bills.create(
        name: 'Power',
        amountMinor: 350000,
        currencyCode: 'LKR',
        dueDate: DateTime(2026, 3, 20),
        reminderDays: 3,
      );
      await sync(DateTime(2026, 3, 17, 10));
      expect(await service.watchUnreadCount().first, 1);
      final id = (await db.select(db.appNotifications).get()).single.id;
      await service.markRead(id);
      expect(await service.watchUnreadCount().first, 0);
      await service.prune(keepDays: 0);
      expect(await db.select(db.appNotifications).get(), isEmpty);
    });

    test('disabled categories create nothing', () async {
      await bills.create(
        name: 'Power',
        amountMinor: 350000,
        currencyCode: 'LKR',
        dueDate: DateTime(2026, 3, 20),
        reminderDays: 3,
      );
      final r = await sync(
        DateTime(2026, 3, 17, 10),
        prefs: const NotificationPrefs(
          enabled: {NotifKind.bill: false, NotifKind.weekly: false},
        ),
      );
      expect(r.created, 0);
    });
  });

  // keep the recurrence import meaningful for monthly anchors used above
  test(
    'anchor sanity',
    () => expect(
      nextOccurrence(DateTime(2026, 1, 31), Frequency.monthly, anchorDay: 31),
      DateTime(2026, 2, 28),
    ),
  );
}
