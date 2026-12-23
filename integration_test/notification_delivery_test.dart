// Real notification delivery on an Android device or emulator.
//
// Needs the notification permission granted to the app, which cannot be done
// from inside the app without tapping a system dialog. Grant it from the host
// once the app is installed (see docs/DEVICE_TEST_REPORT.md):
//   adb shell pm grant com.novacoretechs.expenso_v2 android.permission.POST_NOTIFICATIONS
//
// Run: flutter test integration_test/notification_delivery_test.dart -d <id>
import 'package:expenso_v2/features/notifications/data/notification_gateway.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Future<T> until<T>(
  WidgetTester tester,
  Future<T?> Function() probe, {
  Duration timeout = const Duration(seconds: 180),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    final v = await probe();
    if (v != null) return v;
    await tester.pump(const Duration(seconds: 1));
    await Future<void>.delayed(const Duration(seconds: 1));
  }
  fail('Condition not met within $timeout');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'notifications are delivered, listed, cancelled and de-duplicated',
    (tester) async {
      expect(defaultTargetPlatform, TargetPlatform.android);
      final gateway = LocalNotificationGateway();
      await gateway.init();
      expect(gateway.available, isTrue, reason: 'plugin initialised');

      // The permission is granted by the host before the test (see header).
      // Wait for it, because the app is installed only when the run starts.
      await until<bool>(
        tester,
        () async => await gateway.permissionGranted() ? true : null,
        timeout: const Duration(seconds: 60),
      );
      expect(await gateway.permissionGranted(), isTrue);

      final plugin = FlutterLocalNotificationsPlugin();
      final android = plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()!;
      await plugin.cancelAll();

      // 1. Immediate delivery.
      await gateway.showNow(
        id: 9001,
        title: 'Delivery check',
        body: 'Shown immediately',
        payload: '/bills/example',
      );
      final shown = await until<List<ActiveNotification>>(tester, () async {
        final a = await android.getActiveNotifications();
        return a.any((n) => n.id == 9001) ? a : null;
      }, timeout: const Duration(seconds: 20));
      final n = shown.firstWhere((n) => n.id == 9001);
      expect(n.title, 'Delivery check');
      expect(n.channelId, 'expenso_reminders');

      // 2. Scheduling: pending first, then delivered at the due time.
      await gateway.schedule(
        id: 9002,
        title: 'Scheduled check',
        body: 'Fires shortly',
        at: DateTime.now().add(const Duration(seconds: 20)),
        payload: '/reports/weekly',
      );
      expect(
        (await plugin.pendingNotificationRequests()).map((r) => r.id),
        contains(9002),
      );
      // Inexact alarms may arrive late (documented); allow up to 3 minutes.
      await until<bool>(tester, () async {
        final a = await android.getActiveNotifications();
        return a.any((n) => n.id == 9002) ? true : null;
      });
      expect(
        (await plugin.pendingNotificationRequests()).map((r) => r.id),
        isNot(contains(9002)),
        reason: 'a delivered notification is no longer pending',
      );

      // 3. Editing a reminder replaces it (same id): one pending entry only.
      final later = DateTime.now().add(const Duration(hours: 2));
      await gateway.schedule(id: 9003, title: 'v1', body: 'b', at: later);
      await gateway.schedule(
        id: 9003,
        title: 'v2',
        body: 'b',
        at: later.add(const Duration(minutes: 5)),
      );
      final pending = (await plugin.pendingNotificationRequests())
          .where((r) => r.id == 9003)
          .toList();
      expect(pending, hasLength(1));
      expect(pending.single.title, 'v2');

      // 4. Cancelling removes pending reminders.
      await gateway.cancelPending();
      expect(await plugin.pendingNotificationRequests(), isEmpty);

      await plugin.cancelAll();
    },
  );
}
