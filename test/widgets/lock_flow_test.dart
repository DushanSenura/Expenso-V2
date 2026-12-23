import 'package:expenso_v2/features/authentication/application/session_controller.dart';
import 'package:expenso_v2/features/authentication/domain/pin_service.dart';
import 'package:expenso_v2/features/authentication/presentation/lock_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

void main() {
  Future<RealDbApp> open(
    WidgetTester tester, {
    Size size = const Size(420, 900),
    double scale = 1,
  }) async {
    final app = await RealDbApp.open(
      tester,
      size: size,
      textScale: scale,
      routes: [
        GoRoute(path: '/', builder: (_, _) => const LockScreen()),
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(body: Text('HOME')),
        ),
      ],
      settleFully: false,
    );
    return app;
  }

  Future<void> enter(WidgetTester tester, RealDbApp app, String pin) async {
    for (final d in pin.split('')) {
      await tester.tap(find.text(d));
      await tester.pump();
    }
    await app.settle();
  }

  realDbTest('a wrong PIN counts down, the right one unlocks', (tester) async {
    final app = await open(tester);
    await app.run(() async {
      await app.container.read(pinServiceProvider).setPin('123456');
      await app.container.read(sessionProvider.notifier).enableLock();
    });
    app.container.read(sessionProvider.notifier).lock();
    expect(app.container.read(sessionProvider).locked, isTrue);
    await tester.pump();

    await enter(tester, app, '000000');
    expect(find.textContaining('Incorrect PIN'), findsOneWidget);
    expect(find.textContaining('4 attempt'), findsOneWidget);
    expect(app.container.read(sessionProvider).locked, isTrue);

    await enter(tester, app, '123456');
    expect(app.container.read(sessionProvider).locked, isFalse);
  });

  realDbTest('five wrong PINs trigger a temporary lockout with a countdown', (
    tester,
  ) async {
    final app = await open(tester);
    await app.run(() async {
      await app.container.read(pinServiceProvider).setPin('123456');
    });
    for (var i = 0; i < PinService.maxFreeAttempts; i++) {
      await enter(tester, app, '999999');
    }
    expect(find.textContaining('Too many attempts'), findsOneWidget);
    // Even the right PIN is refused while locked out.
    await enter(tester, app, '123456');
    expect(find.textContaining('Too many attempts'), findsOneWidget);
    // Let the countdown timer run so nothing is left pending.
    await tester.pump(const Duration(minutes: 5));
    await tester.pump();
  });

  realDbTest('the lock screen fits a compact phone at 2x text', (tester) async {
    final app = await open(tester, size: const Size(320, 640), scale: 2);
    await app.settleLoosely();
    expect(tester.takeException(), isNull);
    expect(find.text('Enter your PIN'), findsOneWidget);
  });

  realDbTest('Forgot PIN without a recovery password offers a full reset', (
    tester,
  ) async {
    final app = await open(tester);
    await tester.tap(find.text('Forgot PIN?'));
    await app.settle();
    expect(find.text('Reset Expenso?'), findsOneWidget);
    expect(find.textContaining('permanently erases ALL'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await app.settle();
    expect(find.text('Reset Expenso?'), findsNothing);
  });
}
