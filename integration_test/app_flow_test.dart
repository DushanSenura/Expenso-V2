// Drives the real app UI on a device or emulator:
//
//   flutter test integration_test/app_flow_test.dart -d <device id>
//
// It uses an in-memory database and in-memory secret storage so every run
// starts from a clean install and leaves nothing behind.
import 'dart:io';

import 'package:drift/native.dart';
import 'package:expenso_v2/design_system/clay/clay_button.dart';
import 'package:expenso_v2/app/app.dart';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/core/database/database_provider.dart';
import 'package:expenso_v2/core/security/secret_store.dart';
import 'package:expenso_v2/core/services/receipt_store.dart';
import 'package:expenso_v2/features/authentication/application/session_controller.dart';
import 'package:expenso_v2/features/notifications/data/notification_gateway.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 20),
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'first run: onboarding, profile, account, expense, reports, backup screen',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await db.seedDefaultCategories();
      final tmp = await Directory.systemTemp.createTemp('expenso_it_');
      addTearDown(() => tmp.delete(recursive: true));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
            secretStoreProvider.overrideWithValue(MemorySecretStore()),
            notificationGatewayProvider.overrideWithValue(
              NoopNotificationGateway(),
            ),
            receiptStoreProvider.overrideWith(
              (ref) => DirectoryReceiptStore(Directory('${tmp.path}/receipts')),
            ),
          ],
          child: const ExpensoApp(),
        ),
      );

      // Splash, then onboarding.
      await settle(tester);
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
      expect(find.text('Track Every Expense'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await settle(tester);
      expect(find.text('Plan Your Budget'), findsOneWidget);
      await tester.tap(find.text('Skip').first);
      await settle(tester);

      // Profile setup.
      expect(find.text('Set up your profile'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Dee');
      await tester.pump();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email'),
        'dee@example.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'secret-pass-1',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm password'),
        'secret-pass-1',
      );
      await tester.pump();
      await tester.ensureVisible(find.text('Create profile'));
      await tester.tap(find.text('Create profile'));
      await settle(tester);

      // First sign-in with the new email and password.
      expect(find.text('Sign in'), findsWidgets);
      await tester.enterText(
        find.widgetWithText(TextField, 'Email'),
        'dee@example.com',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Password'),
        'secret-pass-1',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await settle(tester);

      // Then the one-time PIN activation prompt.
      expect(find.text('Activate your PIN'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await settle(tester);

      // Home with no accounts yet.
      expect(find.text('Total Balance'), findsOneWidget);
      expect(find.textContaining('Dee'), findsWidgets);

      // Quick action -> Add expense -> prompted to create an account first.
      await tester.tap(find.widgetWithText(ClayButton, 'Expense'));
      await settle(tester);
      expect(find.text('Create an account first'), findsOneWidget);
      await tester.tap(find.text('Add account'));
      await settle(tester);

      // Create the account with an opening balance.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Account name'),
        'Wallet',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Opening balance (LKR)'),
        '1000',
      );
      await tester.pump();
      await tester.tap(find.text('Save'));
      await settle(tester);

      // Back on the transaction form: enter 250 for Groceries.
      await tester.enterText(find.byType(TextField).first, '250');
      await tester.pump();
      await tester.ensureVisible(find.text('Groceries'));
      await tester.tap(find.text('Groceries'));
      await tester.pump();
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await settle(tester);

      // The dashboard reflects the new balance: 1,000.00 - 250.00.
      expect(find.text('Total Balance'), findsOneWidget);
      expect(find.text('LKR 750.00'), findsWidgets);

      // The spending shows up in recent transactions.
      expect(find.text('Groceries'), findsWidgets);

      // The data is really persisted in the database.
      final tx = await db.select(db.transactions).get();
      expect(tx.length, 1);
      expect(tx.single.amountMinor, 25000);

      // More -> Reports opens, and Backup & restore is reachable.
      await tester.tap(find.text('More').last);
      await settle(tester);
      await tester.tap(find.text('Reports & insights'));
      await settle(tester);
      expect(find.text('Reports'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await settle(tester);
      await tester.scrollUntilVisible(
        find.text('Backup & restore'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Backup & restore'));
      await settle(tester);
      expect(find.text('Create backup'), findsOneWidget);
      expect(find.text('Restore from backup'), findsOneWidget);

      // Nothing in the session threw along the way.
      expect(tester.takeException(), isNull);
      expect(
        ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp).first),
        ).read(sessionProvider).profileDone,
        isTrue,
      );
    },
  );
}
