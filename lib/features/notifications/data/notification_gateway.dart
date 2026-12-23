import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Boundary to the operating system's notification service.
abstract class NotificationGateway {
  /// False when the platform has no usable notification support.
  bool get available;

  /// True when notifications can be scheduled for a future time.
  bool get canSchedule;
  Future<void> init();
  Future<bool> requestPermission();
  Future<void> cancelPending();
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime at,
    String? payload,
  });
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    String? payload,
  });

  /// Payloads carried by notifications the user tapped while the app ran.
  Stream<String> get taps;

  /// Payload of the notification that launched the app from a closed state
  /// (null if it was not started by a notification).
  Future<String?> launchPayload();

  /// Re-reads the device time zone, so reminders are scheduled for the
  /// correct local time after the user travels or changes zone.
  Future<void> refreshTimeZone();

  /// Whether the OS currently lets the app show notifications. The user can
  /// revoke this in system settings at any time.
  Future<bool> permissionGranted();
}

/// Used where the OS offers nothing (web, unsupported desktop) and in tests.
class NoopNotificationGateway implements NotificationGateway {
  @override
  bool get available => false;
  @override
  bool get canSchedule => false;
  @override
  Future<void> init() async {}
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<void> cancelPending() async {}
  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime at,
    String? payload,
  }) async {}
  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {}
  @override
  Stream<String> get taps => const Stream.empty();
  @override
  Future<String?> launchPayload() async => null;
  @override
  Future<void> refreshTimeZone() async {}
  @override
  Future<bool> permissionGranted() async => false;
}

/// Test double that records what would have been shown or scheduled.
class RecordingNotificationGateway extends NoopNotificationGateway {
  final scheduled = <({int id, String title, DateTime at, String? payload})>[];
  final shown = <({int id, String title, String? payload})>[];
  var cancelled = 0;
  var timeZoneRefreshes = 0;

  /// Set to false to simulate the user revoking the permission.
  bool granted = true;
  String? launch;
  @override
  bool get available => true;
  @override
  Future<String?> launchPayload() async => launch;
  @override
  Future<void> refreshTimeZone() async => timeZoneRefreshes++;
  @override
  Future<bool> permissionGranted() async => granted;
  @override
  bool get canSchedule => true;
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<void> cancelPending() async {
    cancelled++;
    scheduled.clear();
  }

  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime at,
    String? payload,
  }) async => scheduled.add((id: id, title: title, at: at, payload: payload));
  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async => shown.add((id: id, title: title, payload: payload));
}

class LocalNotificationGateway implements NotificationGateway {
  final _plugin = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<String>.broadcast();
  bool _ready = false;
  bool _schedulingWorks = true;

  static const _channel = AndroidNotificationDetails(
    'expenso_reminders',
    'Reminders',
    channelDescription: 'Bills, renewals, budgets and weekly reviews',
    importance: Importance.defaultImportance,
  );
  static const _details = NotificationDetails(
    android: _channel,
    iOS: DarwinNotificationDetails(),
    macOS: DarwinNotificationDetails(),
  );

  @override
  bool get available => _ready;

  @override
  bool get canSchedule =>
      _ready &&
      _schedulingWorks &&
      !kIsWeb &&
      defaultTargetPlatform != TargetPlatform.linux;

  @override
  Stream<String> get taps => _taps.stream;

  bool _tzLoaded = false;

  @override
  Future<void> refreshTimeZone() async {
    if (kIsWeb) return;
    try {
      if (!_tzLoaded) {
        tzdata.initializeTimeZones();
        _tzLoaded = true;
      }
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
      _schedulingWorks = true;
    } catch (_) {
      // Without the device zone, scheduling falls back to UTC; disable it
      // rather than fire at the wrong time.
      _schedulingWorks = false;
    }
  }

  @override
  Future<String?> launchPayload() async {
    if (!_ready) return null;
    try {
      final d = await _plugin.getNotificationAppLaunchDetails();
      if (d == null || !d.didNotificationLaunchApp) return null;
      return d.notificationResponse?.payload;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> permissionGranted() async {
    if (!_ready) return false;
    try {
      switch (defaultTargetPlatform) {
        case TargetPlatform.android:
          return await _plugin
                  .resolvePlatformSpecificImplementation<
                    AndroidFlutterLocalNotificationsPlugin
                  >()
                  ?.areNotificationsEnabled() ??
              false;
        case TargetPlatform.iOS:
          final p = await _plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.checkPermissions();
          return p?.isEnabled ?? false;
        case TargetPlatform.macOS:
          final p = await _plugin
              .resolvePlatformSpecificImplementation<
                MacOSFlutterLocalNotificationsPlugin
              >()
              ?.checkPermissions();
          return p?.isEnabled ?? false;
        default:
          return true;
      }
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> init() async {
    if (_ready || kIsWeb) return;
    await refreshTimeZone();
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
          macOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
          linux: LinuxInitializationSettings(defaultActionName: 'Open Expenso'),
          windows: WindowsInitializationSettings(
            appName: 'Expenso V2',
            appUserModelId: 'com.novacoretechs.expenso_v2',
            guid: '5fb5a6a8-1c4e-4f79-9a43-6a3f1d9e2b71',
          ),
        ),
        onDidReceiveNotificationResponse: (r) {
          final p = r.payload;
          if (p != null && p.isNotEmpty) _taps.add(p);
        },
      );
      _ready = true;
    } catch (_) {
      _ready = false;
    }
  }

  @override
  Future<bool> requestPermission() async {
    if (!_ready) return false;
    try {
      switch (defaultTargetPlatform) {
        case TargetPlatform.android:
          return await _plugin
                  .resolvePlatformSpecificImplementation<
                    AndroidFlutterLocalNotificationsPlugin
                  >()
                  ?.requestNotificationsPermission() ??
              false;
        case TargetPlatform.iOS:
          return await _plugin
                  .resolvePlatformSpecificImplementation<
                    IOSFlutterLocalNotificationsPlugin
                  >()
                  ?.requestPermissions(alert: true, badge: true, sound: true) ??
              false;
        case TargetPlatform.macOS:
          return await _plugin
                  .resolvePlatformSpecificImplementation<
                    MacOSFlutterLocalNotificationsPlugin
                  >()
                  ?.requestPermissions(alert: true, badge: true, sound: true) ??
              false;
        default:
          return true; // desktop platforms need no runtime prompt
      }
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> cancelPending() async {
    if (!_ready) return;
    try {
      await _plugin.cancelAllPendingNotifications();
    } catch (_) {}
  }

  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime at,
    String? payload,
  }) async {
    if (!canSchedule) return;
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        notificationDetails: _details,
        // Inexact: no special "exact alarm" permission is needed; reminders
        // may arrive a few minutes late, which suits these use cases.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: payload,
      );
    } catch (_) {
      _schedulingWorks = false;
    }
  }

  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: _details,
        payload: payload,
      );
    } catch (_) {}
  }
}

final notificationGatewayProvider = Provider<NotificationGateway>((ref) {
  if (kIsWeb) return NoopNotificationGateway();
  return LocalNotificationGateway();
});
