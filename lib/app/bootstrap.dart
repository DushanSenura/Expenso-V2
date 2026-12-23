import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/database/database_connection.dart';
import '../core/database/database_encryption.dart';
import '../core/services/receipt_store.dart';
import '../features/backup/data/backup_service.dart';
import '../features/notifications/application/notification_navigation.dart';
import '../features/notifications/application/notification_settings.dart';
import '../features/notifications/data/notification_gateway.dart';
import '../features/notifications/data/notification_service.dart';
import '../features/notifications/domain/notification_payload.dart';
import '../features/recurring_transactions/data/recurring_service.dart';
import '../features/savings_automation/data/automation_service.dart';
import 'app.dart';
import 'database_recovery_app.dart';
import 'theme/theme_controller.dart';

/// Launch-time housekeeping. Every step is idempotent and safe to fail: the
/// app works without it and retries on the next launch.
Future<void> _housekeeping(ProviderContainer c) async {
  Future<void> step(Future<void> Function() f) async {
    try {
      await f();
    } catch (_) {}
  }

  // Catch up on savings rules and recurring items missed while closed.
  await step(() => c.read(automationServiceProvider).reconcile());
  await step(() => c.read(recurringServiceProvider).reconcile());
  // Receipts saved before encryption existed are encrypted in place.
  await step(() async {
    final store = await c.read(receiptStoreProvider.future);
    if (store is DirectoryReceiptStore) await store.encryptLegacy();
  });
  // Receipts left behind by deleted transactions (undo is long over).
  await step(
    () async =>
        (await c.read(backupServiceProvider.future)).deleteUnusedReceipts(),
  );
  // Reminders: set up the OS gateway, then sync the in-app centre and schedule.
  await step(() => c.read(notificationGatewayProvider).init());
  // Launched by tapping a notification? Remember where it should lead; it is
  // opened once the app is unlocked.
  await step(() async {
    final raw = await c.read(notificationGatewayProvider).launchPayload();
    final p = NotificationPayload.decode(raw);
    if (p != null) c.read(pendingNotificationProvider.notifier).offer(p);
  });
  await step(() async {
    await c.read(notificationServiceProvider).prune();
    await c.read(notificationSyncProvider)();
  });
}

Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Encrypt or migrate the database before anything reads it.
  try {
    await DatabaseSession.ensureReady();
  } on DatabaseKeyLostException {
    DatabaseSession.reset();
    runApp(DatabaseRecoveryApp(onRestart: bootstrap));
    return;
  }
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  // Touch the settings so they load before the first sync.
  container.read(notificationSettingsProvider);
  unawaited(_housekeeping(container));
  runApp(
    UncontrolledProviderScope(container: container, child: const ExpensoApp()),
  );
}
