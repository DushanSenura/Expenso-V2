import 'package:drift/native.dart';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/database/database_provider.dart';
import 'package:expenso_v2/core/money/money.dart';
import 'package:expenso_v2/features/accounts/data/account_repository.dart';
import 'package:expenso_v2/features/authentication/application/session_controller.dart';
import 'package:expenso_v2/features/bills/data/bill_repository.dart';
import 'package:expenso_v2/features/bills/data/payment_recorder.dart';
import 'package:expenso_v2/features/budgets/data/budget_repository.dart';
import 'package:expenso_v2/features/budgets/domain/budget_calculations.dart';
import 'package:expenso_v2/features/fixed_deposits/data/fd_repository.dart';
import 'package:expenso_v2/features/fixed_deposits/domain/fd_calculator.dart';
import 'package:expenso_v2/features/notifications/application/notification_navigation.dart';
import 'package:expenso_v2/features/notifications/data/notification_gateway.dart';
import 'package:expenso_v2/features/notifications/data/notification_service.dart';
import 'package:expenso_v2/features/notifications/domain/notification_payload.dart';
import 'package:expenso_v2/features/notifications/domain/notification_planner.dart';
import 'package:expenso_v2/features/recurring_transactions/domain/recurrence.dart';
import 'package:expenso_v2/features/savings_goals/data/goal_repository.dart';
import 'package:expenso_v2/features/subscriptions/data/subscription_repository.dart';
import 'package:expenso_v2/features/transactions/data/transaction_repository.dart';
import 'package:expenso_v2/features/transactions/domain/transaction_input.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('payload', () {
    test('round-trips route and key', () {
      const p = NotificationPayload(
        route: '/bills/abc-1',
        key: 'bill:abc-1:2026-03-20',
      );
      expect(NotificationPayload.decode(p.encode()), p);
    });

    test('a route without a key still works', () {
      final p = NotificationPayload.decode(
        const NotificationPayload(route: '/recurring').encode(),
      );
      expect(p!.route, '/recurring');
      expect(p.key, isNull);
    });

    test('reminders scheduled by older versions (bare route) still open', () {
      final p = NotificationPayload.decode('/goals/g1');
      expect(p!.route, '/goals/g1');
      expect(p.key, isNull);
    });

    test('anything that is not a known app route is rejected', () {
      for (final bad in [
        null,
        '',
        'not a route',
        'https://evil.example/bills/1',
        '/transactions/1',
        '/settings/profile',
        '/bills/',
        '/bills/../backup',
        '/bills/a/b',
        '/bills/${'x' * 80}',
        '{"v":1}',
        '{"r":5}',
        '{not json',
        '[1,2]',
        '{"r":"/lock"}',
      ]) {
        expect(NotificationPayload.decode(bad), isNull, reason: '$bad');
      }
    });
  });

  group('targets', () {
    test('every kind of reminder has a recognised destination', () {
      expect(NotificationTarget.parse('/bills/b1')!.kind, TargetKind.bill);
      expect(
        NotificationTarget.parse('/subscriptions/s1')!.kind,
        TargetKind.subscription,
      );
      expect(
        NotificationTarget.parse('/fixed-deposits/f1')!.kind,
        TargetKind.fixedDeposit,
      );
      expect(NotificationTarget.parse('/goals/g1')!.kind, TargetKind.goal);
      expect(NotificationTarget.parse('/budgets/u1')!.kind, TargetKind.budget);
      expect(NotificationTarget.parse('/recurring')!.isItem, isFalse);
      expect(NotificationTarget.parse('/reports/weekly')!.isItem, isFalse);
      expect(NotificationTarget.parse('/bills/b1')!.id, 'b1');
    });
  });

  group('ids', () {
    test('a colliding id moves to the next free one', () {
      final used = <int>{};
      final a = uniqueNotificationId('same', used);
      final b = uniqueNotificationId('same', used);
      expect(b, isNot(a));
      expect(used, {a, b});
    });
  });

  group('pending notification', () {
    SessionState s({
      bool splash = true,
      bool onboarding = true,
      bool profile = true,
      bool locked = false,
    }) => SessionState(
      splashDone: splash,
      onboardingDone: onboarding,
      profileDone: profile,
      lockEnabled: locked,
      locked: locked,
    );

    test('only opens once the app is ready and unlocked', () {
      expect(canOpenNotifications(s()), isTrue);
      expect(canOpenNotifications(s(locked: true)), isFalse);
      expect(canOpenNotifications(s(splash: false)), isFalse);
      expect(canOpenNotifications(s(onboarding: false)), isFalse);
      expect(canOpenNotifications(s(profile: false)), isFalse);
    });

    test('is remembered until taken, then cleared', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(pendingNotificationProvider.notifier);
      expect(c.read(pendingNotificationProvider), isNull);
      n.offer(const NotificationPayload(route: '/bills/b1'));
      expect(c.read(pendingNotificationProvider)!.route, '/bills/b1');
      expect(n.take()!.route, '/bills/b1');
      expect(n.take(), isNull);
    });

    test('the same tap reported twice in quick succession opens once', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(pendingNotificationProvider.notifier);
      const p = NotificationPayload(route: '/goals/g1', key: 'k');
      final t = DateTime(2026, 1, 1, 9);
      n.offer(p, now: t);
      expect(n.take(), isNotNull);
      n.offer(p, now: t.add(const Duration(seconds: 2))); // duplicate report
      expect(n.take(), isNull);
      n.offer(p, now: t.add(const Duration(seconds: 30))); // genuinely again
      expect(n.take(), isNotNull);
    });

    test('a different notification is never mistaken for a duplicate', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(pendingNotificationProvider.notifier);
      final t = DateTime(2026, 1, 1, 9);
      n.offer(
        const NotificationPayload(route: '/bills/a', key: 'a'),
        now: t,
      );
      n.take();
      n.offer(
        const NotificationPayload(route: '/bills/b', key: 'b'),
        now: t,
      );
      expect(n.take()!.route, '/bills/b');
    });
  });

  group('service', () {
    late AppDatabase db;
    late RecordingNotificationGateway gateway;
    late NotificationService service;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.seedDefaultCategories();
      gateway = RecordingNotificationGateway();
      service = NotificationService(db, gateway);
    });
    tearDown(() => db.close());

    const noWeekly = NotificationPrefs(enabled: {NotifKind.weekly: false});

    Future<SyncResult> sync(DateTime at, {bool system = true}) => service.sync(
      prefs: noWeekly,
      systemEnabled: system,
      currencyCode: 'LKR',
      now: at,
    );

    /// One of every record a reminder can be about.
    Future<Map<String, String>> seedEverything() async {
      final accounts = AccountRepository(db);
      final txs = TransactionRepository(db);
      final recorder = PaymentRecorder(db, txs);
      final acct = await accounts.create(
        name: 'Main',
        type: 'bank',
        currency: Currency.lkr,
        openingBalanceMinor: 100000,
      );
      final bill = await BillRepository(db, recorder).create(
        name: 'Power',
        amountMinor: 1000,
        currencyCode: 'LKR',
        dueDate: DateTime(2026, 3, 20),
        reminderDays: 3,
      );
      final sub = await SubscriptionRepository(db, recorder).create(
        name: 'TV',
        amountMinor: 500,
        currencyCode: 'LKR',
        cycle: Frequency.monthly,
        nextRenewal: DateTime(2026, 3, 22),
        reminderDays: 2,
      );
      final fd = await FdRepository(db).create(
        institution: 'HNB',
        principalMinor: 500000,
        currencyCode: 'LKR',
        rateBp: 800,
        startDate: DateTime(2026, 1, 1),
        maturityDate: DateTime(2026, 3, 25),
        method: InterestMethod.simple,
        reminderDays: 5,
      );
      final goal = await GoalRepository(db, accounts).create(
        name: 'Trip',
        targetMinor: 100000,
        currencyCode: 'LKR',
        deadline: DateTime(2026, 3, 28),
      );
      final budget = await BudgetRepository(db).create(
        name: 'Food',
        limitMinor: 10000,
        currencyCode: 'LKR',
        period: BudgetPeriod.monthly,
      );
      return {
        'bill': bill,
        'sub': sub,
        'fd': fd,
        'goal': goal,
        'budget': budget,
        'acct': acct,
      };
    }

    test(
      'every reminder carries a payload that opens an existing record',
      () async {
        final ids = await seedEverything();
        await sync(DateTime(2026, 3, 10, 12));
        expect(gateway.scheduled, isNotEmpty);
        final routes = <String>{};
        for (final s in gateway.scheduled) {
          final p = NotificationPayload.decode(s.payload);
          expect(p, isNotNull, reason: '${s.title}: ${s.payload}');
          expect(p!.key, isNotNull);
          routes.add(p.route);
          expect(
            (await service.resolve(p.route)).missing,
            isFalse,
            reason: p.route,
          );
        }
        expect(
          routes,
          containsAll({
            '/bills/${ids['bill']}',
            '/subscriptions/${ids['sub']}',
            '/fixed-deposits/${ids['fd']}',
            '/goals/${ids['goal']}',
          }),
        );
      },
    );

    test(
      'when records vanish, their notification resolves to the centre',
      () async {
        final ids = await seedEverything();
        for (final route in [
          '/bills/${ids['bill']}',
          '/subscriptions/${ids['sub']}',
          '/fixed-deposits/${ids['fd']}',
          '/goals/${ids['goal']}',
          '/budgets/${ids['budget']}',
        ]) {
          expect(
            (await service.resolve(route)).missing,
            isFalse,
            reason: route,
          );
        }
        // What a restore of an older backup (or a reset) does to records.
        await db.customStatement('DELETE FROM bills');
        await db.customStatement('DELETE FROM subscriptions');
        await db.customStatement('DELETE FROM fixed_deposits');
        await db.customStatement('DELETE FROM rule_allocations');
        await db.customStatement('DELETE FROM goal_contributions');
        await db.customStatement('DELETE FROM savings_goals');
        await db.customStatement('DELETE FROM budget_plans');
        for (final route in [
          '/bills/${ids['bill']}',
          '/subscriptions/${ids['sub']}',
          '/fixed-deposits/${ids['fd']}',
          '/goals/${ids['goal']}',
          '/budgets/${ids['budget']}',
        ]) {
          final r = await service.resolve(route);
          expect(r.missing, isTrue, reason: route);
          expect(r.route, '/notifications');
        }
      },
    );

    test(
      'screens without a record always open; unknown routes fall back',
      () async {
        expect((await service.resolve('/recurring')).route, '/recurring');
        expect((await service.resolve('/reports/weekly')).missing, isFalse);
        expect((await service.resolve('/backup')).missing, isTrue);
        expect(
          (await service.resolve('https://x.example')).route,
          '/notifications',
        );
      },
    );

    test('tapping marks only the matching in-app entry as read', () async {
      await seedEverything();
      await sync(DateTime(2026, 3, 20, 12)); // bill + others now due
      final rows = await db.select(db.appNotifications).get();
      expect(rows.length, greaterThan(1));
      expect(rows.every((r) => r.readAt == null), isTrue);
      final target = rows.first;
      await service.markReadByKey(target.dedupeKey);
      final after = await db.select(db.appNotifications).get();
      expect(after.firstWhere((r) => r.id == target.id).readAt, isNotNull);
      expect(after.where((r) => r.readAt == null).length, rows.length - 1);
      await service.markReadByKey('does-not-exist'); // harmless
    });

    test(
      'a record deleted after scheduling leaves no reminder after the next sync',
      () async {
        final ids = await seedEverything();
        await sync(DateTime(2026, 3, 10, 12));
        expect(
          gateway.scheduled.any((s) => s.payload!.contains(ids['bill']!)),
          isTrue,
        );
        await db.customStatement('DELETE FROM bills');
        await sync(DateTime(2026, 3, 10, 12, 5));
        expect(
          gateway.scheduled.any((s) => s.payload!.contains(ids['bill']!)),
          isFalse,
        );
        // The same reminder is never scheduled twice.
        final keys = gateway.scheduled.map((s) => s.id).toList();
        expect(keys.length, keys.toSet().length);
      },
    );

    test('state-based alerts are shown once, with a payload', () async {
      final ids = await seedEverything();
      final cat = (await db.select(db.categories).get())
          .firstWhere((c) => c.kind == 'expense')
          .id;
      final acct = ids['acct']!;
      await TransactionRepository(db).add(
        TransactionInput(
          type: 'expense',
          amountMinor: 9500,
          currencyCode: 'LKR',
          accountId: acct,
          categoryId: cat,
          occurredAt: DateTime.now(),
        ),
      );
      final now = DateTime.now();
      await service.sync(
        prefs: noWeekly,
        systemEnabled: true,
        currencyCode: 'LKR',
        now: now,
      );
      final first = gateway.shown.length;
      expect(first, greaterThan(0));
      expect(
        NotificationPayload.decode(gateway.shown.first.payload),
        isNotNull,
      );
      await service.sync(
        prefs: noWeekly,
        systemEnabled: true,
        currencyCode: 'LKR',
        now: now,
      );
      expect(gateway.shown.length, first); // not raised again
    });
  });

  group('sync provider', () {
    late AppDatabase db;
    late RecordingNotificationGateway gateway;
    late ProviderContainer c;

    Future<void> setUpContainer({bool system = true}) async {
      SharedPreferences.setMockInitialValues({
        if (system) 'notif_system': true,
        'notif_enabled_weekly': false,
      });
      final prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.seedDefaultCategories();
      gateway = RecordingNotificationGateway();
      c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          notificationGatewayProvider.overrideWithValue(gateway),
          notificationAutoSyncDelayProvider.overrideWithValue(
            const Duration(milliseconds: 50),
          ),
        ],
      );
      addTearDown(() async {
        c.dispose();
        await db.close();
      });
    }

    Future<String> addBill() async {
      final recorder = PaymentRecorder(db, TransactionRepository(db));
      return BillRepository(db, recorder).create(
        name: 'Power',
        amountMinor: 1000,
        currencyCode: 'LKR',
        dueDate: DateTime.now().add(const Duration(days: 20)),
        reminderDays: 3,
      );
    }

    test('the device time zone is re-read on every sync', () async {
      await setUpContainer();
      await c.read(notificationSyncProvider)();
      await c.read(notificationSyncProvider)();
      expect(gateway.timeZoneRefreshes, 2);
    });

    test(
      'revoking the permission stops scheduling without losing in-app reminders',
      () async {
        await setUpContainer();
        await addBill();
        await c.read(notificationSyncProvider)();
        expect(gateway.scheduled, isNotEmpty);

        gateway.granted = false;
        await c.read(notificationSyncProvider)();
        expect(gateway.scheduled, isEmpty);

        gateway.granted = true;
        await c.read(notificationSyncProvider)();
        expect(gateway.scheduled, isNotEmpty);
      },
    );

    test(
      'turning system notifications off cancels what was scheduled',
      () async {
        await setUpContainer(system: false);
        await addBill();
        await c.read(notificationSyncProvider)();
        expect(gateway.scheduled, isEmpty);
        expect(gateway.cancelled, greaterThan(0));
      },
    );

    test(
      'data changes reschedule on their own, so a stale reminder never lingers',
      () async {
        await setUpContainer();
        c.read(notificationAutoSyncProvider); // what the app does at start-up
        final id = await addBill();
        await Future<void>.delayed(const Duration(milliseconds: 400));
        expect(gateway.scheduled.any((s) => s.payload!.contains(id)), isTrue);

        // e.g. the bill is removed (restore, reset) while the app stays open.
        await db.customStatement('DELETE FROM bills');
        db.markTablesUpdated({db.bills});
        await Future<void>.delayed(const Duration(milliseconds: 400));
        expect(gateway.scheduled.any((s) => s.payload!.contains(id)), isFalse);
      },
    );

    test('several quick changes cause one rebuild, not many', () async {
      await setUpContainer();
      c.read(notificationAutoSyncProvider);
      final before = gateway.cancelled;
      for (var i = 0; i < 5; i++) {
        db.markTablesUpdated({db.bills});
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(gateway.cancelled - before, 1);
    });
  });
}
