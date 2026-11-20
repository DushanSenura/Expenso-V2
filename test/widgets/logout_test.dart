import 'package:flutter/material.dart';
import 'package:expenso_v2/core/security/secret_store.dart';
import 'package:expenso_v2/features/authentication/domain/credential_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/app_harness.dart';

Future<void> tapLogOut(WidgetTester tester) async {
  await tester.tap(find.text('More').last);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(find.text('Log out'), 300);
  await tester.tap(find.text('Log out'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Log out returns to sign in, and the password signs back in', (
    tester,
  ) async {
    final secrets = MemorySecretStore();
    SharedPreferences.setMockInitialValues({});
    await CredentialService(
      secrets,
      await SharedPreferences.getInstance(),
    ).set('dee@example.com', 'secret-pass-1');

    await pumpExpenso(tester, secrets: secrets);
    await tapLogOut(tester);
    expect(find.text('Log out?'), findsOneWidget);
    await tester.tap(find.text('Log out').last);
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsWidgets);

    // Wrong password is refused.
    await tester.enterText(
      find.widgetWithText(TextField, 'Email'),
      'dee@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'wrong-pass-0',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.textContaining('incorrect'), findsOneWidget);

    // Right one opens the app.
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'secret-pass-1',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Total Balance'), findsOneWidget);
  });

  testWidgets('A profile without a password creates its sign-in', (
    tester,
  ) async {
    await pumpExpenso(tester);
    await tapLogOut(tester);
    await tester.tap(find.text('Log out').last);
    await tester.pumpAndSettle();
    expect(find.text('Create your sign-in'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Email'),
      'dee@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'secret-pass-1',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Confirm password'),
      'secret-pass-1',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create sign-in'));
    await tester.pumpAndSettle();
    // The PIN step was already answered, so this goes straight to Home.
    expect(find.text('Total Balance'), findsOneWidget);
  });
}
