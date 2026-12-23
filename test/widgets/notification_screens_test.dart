import 'package:expenso_v2/app/theme/app_theme.dart';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:expenso_v2/core/database/app_database.dart';
import 'package:expenso_v2/features/backup/presentation/backup_screen.dart';
import 'package:expenso_v2/features/notifications/data/notification_gateway.dart';
import 'package:expenso_v2/features/notifications/data/notification_service.dart';
import 'package:expenso_v2/features/notifications/presentation/notification_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SharedPreferences> pump(
  WidgetTester tester,
  Widget home,
  List<Override> overrides,
) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.binding.setSurfaceSize(const Size(500, 1800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        notificationSyncProvider.overrideWith(
          (ref) =>
              () async => const SyncResult(created: 0, scheduled: 0),
        ),
        notificationGatewayProvider.overrideWith(
          (ref) => NoopNotificationGateway(),
        ),
        ...overrides,
      ],
      child: MaterialApp(theme: AppTheme.light(), home: home),
    ),
  );
  await tester.pumpAndSettle();
  return prefs;
}

void main() {
  final now = DateTime(2026, 3, 10, 9);
  AppNotification n(String id, String title, {bool read = false}) =>
      AppNotification(
        id: id,
        dedupeKey: id,
        kind: 'bill',
        title: title,
        body: 'Body of $title',
        route: '/bills/x',
        createdAt: now,
        readAt: read ? now : null,
      );

  testWidgets('centre lists entries with unread emphasis', (tester) async {
    await pump(tester, const NotificationCenterScreen(), [
      appNotificationsProvider.overrideWith(
        (ref) => Stream.value([
          n('1', 'Power due tomorrow'),
          n('2', 'Old news', read: true),
        ]),
      ),
    ]);
    expect(find.text('Power due tomorrow'), findsOneWidget);
    expect(find.text('Old news'), findsOneWidget);
    final unread = tester.widget<Text>(find.text('Power due tomorrow'));
    final read = tester.widget<Text>(find.text('Old news'));
    expect(unread.style?.fontWeight, FontWeight.w700);
    expect(read.style?.fontWeight, FontWeight.w400);
    expect(find.byTooltip('Mark all as read'), findsOneWidget);
  });

  testWidgets('centre shows a friendly empty state', (tester) async {
    await pump(tester, const NotificationCenterScreen(), [
      appNotificationsProvider.overrideWith(
        (ref) => Stream.value(const <AppNotification>[]),
      ),
    ]);
    expect(find.text('You are all caught up'), findsOneWidget);
  });

  testWidgets(
    'settings persist category toggles and explain unsupported platforms',
    (tester) async {
      final prefs = await pump(tester, const NotificationSettingsScreen(), []);
      expect(
        find.textContaining('Not available on this platform'),
        findsOneWidget,
      );
      expect(find.text('Bill reminders'), findsOneWidget);
      await tester.tap(find.text('Bill reminders'));
      await tester.pumpAndSettle();
      expect(prefs.getBool('notif_enabled_bill'), false);
      await tester.tap(find.text('Bill reminders'));
      await tester.pumpAndSettle();
      expect(prefs.getBool('notif_enabled_bill'), true);
      // Quiet hours reveal their time rows.
      expect(find.text('Starts'), findsNothing);
      await tester.tap(find.text('Quiet hours'));
      await tester.pumpAndSettle();
      expect(find.text('Starts'), findsOneWidget);
      expect(prefs.getBool('notif_quiet_on'), true);
    },
  );

  testWidgets(
    'backup screen explains scope and guards the destructive action',
    (tester) async {
      await pump(tester, const BackupScreen(), []);
      expect(find.text('Create backup'), findsOneWidget);
      expect(find.text('Restore from backup'), findsOneWidget);
      expect(
        find.textContaining('Never included: your app-lock PIN'),
        findsOneWidget,
      );
      await tester.tap(find.text('Clear all financial data'));
      await tester.pumpAndSettle();
      expect(find.text('Type DELETE to confirm'), findsOneWidget);
      // Wrong confirmation text deletes nothing (no service is even reached).
      await tester.enterText(find.byType(TextField), 'delete me');
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing was deleted.'), findsOneWidget);
      await tester.pump(
        const Duration(seconds: 1),
      ); // let the delayed controller disposal run
    },
  );

  testWidgets('settings warn when the OS has blocked notifications', (
    tester,
  ) async {
    final gateway = RecordingNotificationGateway()..granted = false;
    SharedPreferences.setMockInitialValues({'notif_system': true});
    final prefs = await SharedPreferences.getInstance();
    await tester.binding.setSurfaceSize(const Size(500, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          notificationGatewayProvider.overrideWithValue(gateway),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const NotificationSettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Notifications are blocked'), findsOneWidget);

    gateway.granted = true;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          notificationGatewayProvider.overrideWithValue(gateway),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const NotificationSettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Notifications are blocked'), findsNothing);
  });
}
