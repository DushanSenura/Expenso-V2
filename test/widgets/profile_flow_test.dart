import 'dart:async';

import 'package:expenso_v2/app/router/route_names.dart';
import 'package:expenso_v2/features/authentication/application/session_controller.dart';
import 'package:expenso_v2/features/profile/data/profile_repository.dart';
import 'package:expenso_v2/features/profile/presentation/profile_setup_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/real_db_harness.dart';

void main() {
  Future<RealDbApp> open(WidgetTester tester, {bool editing = false}) =>
      RealDbApp.open(
        tester,
        settleFully: !editing,
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => editing
                ? const Scaffold(body: Text('HOME'))
                : const ProfileSetupScreen(),
            routes: [
              GoRoute(
                path: 'edit',
                builder: (_, _) => const ProfileSetupScreen(editing: true),
              ),
            ],
          ),
          GoRoute(
            path: RouteNames.pinSetup,
            builder: (_, _) => const Scaffold(body: Text('PIN PAGE')),
          ),
        ],
      );

  Future<void> fill(WidgetTester tester, String label, String text) async {
    final f = find.widgetWithText(TextFormField, label);
    await tester.ensureVisible(f);
    await tester.enterText(f, text);
    await tester.pump();
  }

  Future<void> submit(WidgetTester tester, RealDbApp app, String label) async {
    final b = find.widgetWithText(FilledButton, label);
    tester.widget<FilledButton>(b).onPressed!();
    await tester.pump();
    await app.settle();
  }

  realDbTest('required fields and a bad email are refused with messages', (
    tester,
  ) async {
    final app = await open(tester);
    await submit(tester, app, 'Finish');
    expect(find.text('Please choose a password'), findsOneWidget);
    expect(find.text('Please enter your email'), findsOneWidget);
    await fill(tester, 'Name', 'Dee');
    await fill(tester, 'Email', 'not-an-email');
    await fill(tester, 'Password', 'short');
    await fill(tester, 'Confirm password', 'different');
    await submit(tester, app, 'Finish');
    expect(find.textContaining('at least 8'), findsOneWidget);
    expect(find.textContaining('valid email'), findsOneWidget);
    expect(await app.run(() => app.db.select(app.db.profiles).get()), isEmpty);
  });

  realDbTest('a valid profile is saved and the password is stored hashed', (
    tester,
  ) async {
    final app = await open(tester);
    await fill(tester, 'Name', 'Dee Example');
    await fill(tester, 'Email', 'dee@example.com');
    await fill(tester, 'Password', 'a-long-secret-1');
    await fill(tester, 'Confirm password', 'a-long-secret-1');
    // Turn the PIN step off so the flow completes in this screen.
    final lock = find.widgetWithText(SwitchListTile, 'Protect with a PIN');
    await tester.ensureVisible(lock);
    final on = tester.widget<SwitchListTile>(lock).value;
    if (on) await tester.tap(lock);
    await tester.pump();
    await submit(tester, app, 'Finish');

    final p = (await app.run(
      () => app.db.select(app.db.profiles).get(),
    )).single;
    expect(p.name, 'Dee Example');
    expect(p.email, 'dee@example.com');
    expect(app.container.read(sessionProvider).profileDone, isTrue);
    final creds = app.container.read(credentialServiceProvider);
    expect(await app.run(creds.hasCredentials), isTrue);
    final ok = await app.run(
      () => creds.verify('dee@example.com', 'a-long-secret-1'),
    );
    final bad = await app.run(
      () => creds.verify('dee@example.com', 'wrong-password'),
    );
    expect(ok.result.name, isNot(equals(bad.result.name)));
  });

  realDbTest('with the PIN switch on, saving continues to PIN setup', (
    tester,
  ) async {
    final app = await open(tester);
    await fill(tester, 'Name', 'Dee');
    await fill(tester, 'Email', 'dee@example.com');
    await fill(tester, 'Password', 'a-long-secret-1');
    await fill(tester, 'Confirm password', 'a-long-secret-1');
    final lock = find.widgetWithText(SwitchListTile, 'Protect with a PIN');
    await tester.ensureVisible(lock);
    if (!tester.widget<SwitchListTile>(lock).value) await tester.tap(lock);
    await tester.pump();
    await submit(tester, app, 'Continue');
    expect(find.text('PIN PAGE'), findsOneWidget);
    expect(
      (await app.run(() => app.db.select(app.db.profiles).get())).length,
      1,
    );
  });

  realDbTest('editing keeps the stored values and saves changes', (
    tester,
  ) async {
    final app = await open(tester, editing: true);
    unawaited(app.router.push('/edit'));
    await app.settleLoosely();
    await app.write(
      () => app.container
          .read(profileRepositoryProvider)
          .save(
            name: 'Old Name',
            email: 'old@example.com',
            avatarPath: null,
            country: null,
            currencyCode: 'LKR',
            weekStartDay: 1,
          ),
    );
    await app.settleLoosely();
    expect(find.text('Old Name'), findsOneWidget);
    await fill(tester, 'Name', 'New Name');
    // No password exists yet in a fresh database, so one is required.
    await fill(tester, 'Password', 'a-long-secret-1');
    await fill(tester, 'Confirm password', 'a-long-secret-1');
    await submit(tester, app, 'Save');
    final p = (await app.run(
      () => app.db.select(app.db.profiles).get(),
    )).single;
    expect(p.name, 'New Name');
    expect(p.email, 'old@example.com');
  });
}
