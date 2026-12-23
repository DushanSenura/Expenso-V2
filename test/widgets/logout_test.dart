import 'package:expenso_v2/features/authentication/application/session_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_harness.dart';

void main() {
  testWidgets('Log out locks the app when a PIN is set', (tester) async {
    await pumpExpenso(tester, prefs: {'lock_enabled': true});
    // A cold start with a PIN begins locked; unlock like a correct PIN would.
    ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    ).read(sessionProvider.notifier).unlock();
    await tester.pumpAndSettle();
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Log out'), 300);
    // Scroll on to the end so the button clears the floating bottom bar.
    await tester.drag(find.byType(ListView).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    expect(find.text('Log out?'), findsOneWidget);
    await tester.tap(find.text('Log out').last);
    await tester.pumpAndSettle();
    expect(find.text('Enter your PIN'), findsOneWidget);
  });

  testWidgets('Log out without a PIN offers to set one', (tester) async {
    await pumpExpenso(tester);
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Log out'), 300);
    // Scroll on to the end so the button clears the floating bottom bar.
    await tester.drag(find.byType(ListView).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    expect(find.text('Set a PIN to log out'), findsOneWidget);
  });
}
