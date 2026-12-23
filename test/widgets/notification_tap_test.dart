import 'dart:async';

import 'package:drift/native.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/authentication/application/session_controller.dart';
import 'package:expenso_v2/features/notifications/application/notification_navigation.dart';
import 'package:expenso_v2/features/notifications/data/notification_gateway.dart';
import 'package:expenso_v2/features/notifications/data/notification_service.dart';
import 'package:expenso_v2/features/notifications/domain/notification_payload.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/app_harness.dart';

/// A gateway whose taps the test controls, like the OS would.
class _TapGateway extends NoopNotificationGateway {
  final controller = StreamController<String>.broadcast();
  Future<void> dispose() => controller.close();
  @override
  Stream<String> get taps => controller.stream;
}

/// Pretends these records exist or not, and records what was marked read.
class _FakeService extends NotificationService {
  _FakeService(super.db, super.g);
  final existing = <String>{};
  final markedRead = <String>[];

  @override
  Future<ResolvedRoute> resolve(String route) async {
    final t = NotificationTarget.parse(route);
    if (t == null || (t.isItem && !existing.contains(route))) {
      return const ResolvedRoute('/notifications', missing: true);
    }
    return ResolvedRoute(route);
  }

  @override
  Future<void> markReadByKey(String key) async => markedRead.add(key);
}

void main() {
  late _TapGateway gateway;
  late _FakeService service;
  late AppDatabase db;
  var syncs = 0;

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    Map<String, Object> prefs = const {},
  }) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    gateway = _TapGateway();
    addTearDown(gateway.dispose);
    addTearDown(gateway.dispose);
    service = _FakeService(db, gateway);
    syncs = 0;
    await pumpExpenso(
      tester,
      prefs: prefs,
      overrides: [
        notificationGatewayProvider.overrideWithValue(gateway),
        notificationServiceProvider.overrideWithValue(service),
        notificationSyncProvider.overrideWithValue(() async {
          syncs++;
          return const SyncResult(created: 0, scheduled: 0);
        }),
        appNotificationsProvider.overrideWith((ref) => Stream.value(const [])),
      ],
    );
    return ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
  }

  Future<void> tap(WidgetTester tester, NotificationPayload p) async {
    gateway.controller.add(p.encode());
    await tester.pumpAndSettle();
  }

  testWidgets('a tap opens its screen and marks the entry read', (
    tester,
  ) async {
    await pump(tester);
    await tap(
      tester,
      const NotificationPayload(
        route: '/notifications',
        key: 'weekly:2026-03-02',
      ),
    );
    expect(find.text('You are all caught up'), findsOneWidget);
    expect(find.text('That item no longer exists'), findsNothing);
    expect(service.markedRead, ['weekly:2026-03-02']);
    expect(syncs, greaterThanOrEqualTo(1)); // a sync may create the entry first
  });

  testWidgets('a tap on a locked app waits for the PIN, then opens', (
    tester,
  ) async {
    final c = await pump(tester, prefs: {'lock_enabled': true});
    expect(find.text('Enter your PIN'), findsOneWidget);

    await tap(
      tester,
      const NotificationPayload(route: '/notifications', key: 'k1'),
    );
    // Still locked: nothing opened, nothing leaked, nothing lost.
    expect(find.text('Enter your PIN'), findsOneWidget);
    expect(find.text('You are all caught up'), findsNothing);
    expect(service.markedRead, isEmpty);
    expect(c.read(pendingNotificationProvider), isNotNull);

    c.read(sessionProvider.notifier).unlock();
    await tester.pumpAndSettle();
    expect(find.text('Enter your PIN'), findsNothing);
    expect(find.text('You are all caught up'), findsOneWidget);
    expect(service.markedRead, ['k1']);
    expect(c.read(pendingNotificationProvider), isNull);
  });

  testWidgets('a notification that launched the app opens after unlock', (
    tester,
  ) async {
    final c = await pump(tester, prefs: {'lock_enabled': true});
    // What bootstrap does after reading the OS launch details.
    c
        .read(pendingNotificationProvider.notifier)
        .offer(NotificationPayload.decode('/notifications')!);
    await tester.pumpAndSettle();
    expect(find.text('Enter your PIN'), findsOneWidget);
    c.read(sessionProvider.notifier).unlock();
    await tester.pumpAndSettle();
    expect(find.text('You are all caught up'), findsOneWidget);
  });

  testWidgets('a deleted destination opens the centre with an explanation', (
    tester,
  ) async {
    await pump(tester);
    await tap(
      tester,
      const NotificationPayload(
        route: '/bills/gone',
        key: 'bill:gone:2026-03-20',
      ),
    );
    expect(find.text('That item no longer exists'), findsOneWidget);
    expect(find.text('You are all caught up'), findsOneWidget);
    expect(service.markedRead, ['bill:gone:2026-03-20']);
  });

  testWidgets('an existing item opens its own screen, not the centre', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final svc = _FakeService(db, NoopNotificationGateway())
      ..existing.add('/bills/b1');
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('HOME')),
        GoRoute(
          path: '/bills/:id',
          builder: (_, s) => Text('BILL ${s.pathParameters['id']}'),
        ),
        GoRoute(
          path: '/notifications',
          builder: (_, _) => const Text('CENTRE'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await openNotificationPayload(
      service: svc,
      router: router,
      payload: const NotificationPayload(route: '/bills/b1', key: 'bill:b1:x'),
    );
    await tester.pumpAndSettle();
    expect(find.text('BILL b1'), findsOneWidget);
    expect(svc.markedRead, ['bill:b1:x']);

    await openNotificationPayload(
      service: svc,
      router: router,
      payload: const NotificationPayload(route: '/bills/b2'),
    );
    await tester.pumpAndSettle();
    expect(find.text('CENTRE'), findsOneWidget); // b2 does not exist
  });

  testWidgets('garbage payloads are ignored', (tester) async {
    final c = await pump(tester);
    gateway.controller.add('https://evil.example');
    gateway.controller.add('{"r":"/backup"}');
    gateway.controller.add('');
    await tester.pumpAndSettle();
    expect(c.read(pendingNotificationProvider), isNull);
    expect(find.text('You are all caught up'), findsNothing);
    expect(service.markedRead, isEmpty);
  });

  testWidgets('the same tap reported twice opens one screen', (tester) async {
    await pump(tester);
    const p = NotificationPayload(route: '/notifications', key: 'dup');
    gateway.controller.add(p.encode());
    gateway.controller.add(p.encode());
    await tester.pumpAndSettle();
    expect(service.markedRead, ['dup']);
    expect(find.text('You are all caught up'), findsOneWidget);
  });
}
