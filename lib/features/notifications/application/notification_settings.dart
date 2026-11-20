import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme_controller.dart';
import '../domain/notification_planner.dart';

class NotificationSettings {
  const NotificationSettings({
    required this.prefs,
    required this.systemEnabled,
  });
  final NotificationPrefs prefs;

  /// Whether the user turned on system (OS) notifications. In-app reminders
  /// are always available.
  final bool systemEnabled;
}

/// Persisted notification preferences. All keys start with `notif_` so a
/// backup can include them as one group.
class NotificationSettingsController extends Notifier<NotificationSettings> {
  static const _system = 'notif_system';
  static const _hour = 'notif_hour';
  static const _minute = 'notif_minute';
  static const _lead = 'notif_lead_days';
  static const _quietOn = 'notif_quiet_on';
  static const _quietStart = 'notif_quiet_start';
  static const _quietEnd = 'notif_quiet_end';
  static const _wDay = 'notif_weekly_day';
  static const _wHour = 'notif_weekly_hour';
  static const _wMin = 'notif_weekly_min';
  static String _enabled(String kind) => 'notif_enabled_$kind';

  @override
  NotificationSettings build() {
    final p = ref.watch(sharedPreferencesProvider);
    return NotificationSettings(
      systemEnabled: p.getBool(_system) ?? false,
      prefs: NotificationPrefs(
        enabled: {
          for (final k in NotifKind.all) k: p.getBool(_enabled(k)) ?? true,
        },
        hour: p.getInt(_hour) ?? 9,
        minute: p.getInt(_minute) ?? 0,
        leadDays: p.getInt(_lead) ?? 3,
        quietOn: p.getBool(_quietOn) ?? false,
        quietStartMin: p.getInt(_quietStart) ?? 22 * 60,
        quietEndMin: p.getInt(_quietEnd) ?? 7 * 60,
        weeklyDay: p.getInt(_wDay) ?? DateTime.sunday,
        weeklyHour: p.getInt(_wHour) ?? 18,
        weeklyMinute: p.getInt(_wMin) ?? 0,
      ),
    );
  }

  Future<void> setSystemEnabled(bool v) async {
    await ref.read(sharedPreferencesProvider).setBool(_system, v);
    ref.invalidateSelf();
  }

  Future<void> setKind(String kind, bool v) async {
    await ref.read(sharedPreferencesProvider).setBool(_enabled(kind), v);
    ref.invalidateSelf();
  }

  Future<void> setReminderTime(int hour, int minute) async {
    final p = ref.read(sharedPreferencesProvider);
    await p.setInt(_hour, hour);
    await p.setInt(_minute, minute);
    ref.invalidateSelf();
  }

  Future<void> setLeadDays(int days) async {
    await ref.read(sharedPreferencesProvider).setInt(_lead, days.clamp(0, 60));
    ref.invalidateSelf();
  }

  Future<void> setQuiet({required bool on, int? startMin, int? endMin}) async {
    final p = ref.read(sharedPreferencesProvider);
    await p.setBool(_quietOn, on);
    if (startMin != null) await p.setInt(_quietStart, startMin);
    if (endMin != null) await p.setInt(_quietEnd, endMin);
    ref.invalidateSelf();
  }

  Future<void> setWeekly({int? day, int? hour, int? minute}) async {
    final p = ref.read(sharedPreferencesProvider);
    if (day != null) await p.setInt(_wDay, day);
    if (hour != null) await p.setInt(_wHour, hour);
    if (minute != null) await p.setInt(_wMin, minute);
    ref.invalidateSelf();
  }
}

final notificationSettingsProvider =
    NotifierProvider<NotificationSettingsController, NotificationSettings>(
      NotificationSettingsController.new,
    );
