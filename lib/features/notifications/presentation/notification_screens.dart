import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design_system/components/error_state.dart';
import '../../../core/utils/app_dates.dart';
import '../../../core/database/app_database.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../design_system/components/empty_state.dart';
import '../application/notification_settings.dart';
import '../data/notification_gateway.dart';
import '../data/notification_service.dart';
import '../domain/notification_planner.dart';
import '../../../design_system/components/brand_loader.dart';

IconData kindIcon(String kind) => switch (kind) {
  NotifKind.budget => Icons.pie_chart_outline,
  NotifKind.bill => Icons.receipt_long_outlined,
  NotifKind.subscription => Icons.subscriptions_outlined,
  NotifKind.deposit => Icons.savings_outlined,
  NotifKind.goal => Icons.flag_outlined,
  NotifKind.weekly => Icons.event_note_outlined,
  NotifKind.recurring => Icons.autorenew,
  NotifKind.milestone => Icons.emoji_events_outlined,
  _ => Icons.notifications_none,
};

/// Bell with an unread badge, for headers.
class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadNotificationsProvider).value ?? 0;
    final label = unread == 0
        ? 'Notifications'
        : 'Notifications, $unread unread';
    return Semantics(
      label: label,
      button: true,
      excludeSemantics: true,
      onTap: () => context.push('/notifications'),
      child: IconButton(
        tooltip: label,
        onPressed: () => context.push('/notifications'),
        icon: Badge(
          // Dark red: white badge text needs 4.5:1 contrast.
          backgroundColor: const Color(0xFFB91C1C),
          textColor: Colors.white,
          isLabelVisible: unread > 0,
          label: Text(unread > 99 ? '99+' : '$unread'),
          child: const Icon(Icons.notifications_none),
        ),
      ),
    );
  }
}

class NotificationCenterScreen extends ConsumerStatefulWidget {
  const NotificationCenterScreen({super.key, this.itemMissing = false});

  /// Set when a tapped notification pointed at something that was deleted.
  final bool itemMissing;
  @override
  ConsumerState<NotificationCenterScreen> createState() => _CenterState();
}

class _CenterState extends ConsumerState<NotificationCenterScreen> {
  @override
  void initState() {
    super.initState();
    // Bring the centre up to date whenever it is opened.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref
          .read(notificationSyncProvider)()
          .catchError((Object _) => const SyncResult(created: 0, scheduled: 0));
    });
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(appNotificationsProvider);
    final svc = ref.read(notificationServiceProvider);
    final df = AppDates.monthDay().add_jm();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          IconButton(
            tooltip: 'Mark all as read',
            icon: const Icon(Icons.done_all),
            onPressed: svc.markAllRead,
          ),
          IconButton(
            tooltip: 'Notification settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings/notifications'),
          ),
        ],
      ),
      body: Column(
        children: [
          if (widget.itemMissing)
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('That item no longer exists'),
              subtitle: Text('It was deleted after this reminder was sent.'),
            ),
          Expanded(child: _list(async, svc, df)),
        ],
      ),
    );
  }

  Widget _list(
    AsyncValue<List<AppNotification>> async,
    NotificationService svc,
    DateFormat df,
  ) {
    return async.when(
      loading: () => const Center(child: BrandLoader()),
      error: (_, _) => ErrorState(
        what: 'notifications',
        onRetry: () => ref.invalidate(appNotificationsProvider),
      ),
      data: (list) {
        if (list.isEmpty) {
          return const EmptyState(
            icon: Icons.notifications_none,
            title: 'You are all caught up',
            message:
                'Reminders for bills, budgets, renewals and your weekly review appear here.',
          );
        }
        return RefreshIndicator(
          onRefresh: () async {
            await ref.read(notificationSyncProvider)();
          },
          child: ListView.separated(
            padding: const EdgeInsets.only(bottom: 40),
            itemCount: list.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final n = list[i];
              final unread = n.readAt == null;
              return ListTile(
                leading: Icon(
                  kindIcon(n.kind),
                  color: unread ? AppColors.cyan : null,
                ),
                title: Text(
                  n.title,
                  style: TextStyle(
                    fontWeight: unread ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
                subtitle: Text('${n.body}\n${df.format(n.createdAt)}'),
                isThreeLine: true,
                trailing: unread
                    ? const Icon(Icons.circle, size: 10, color: AppColors.cyan)
                    : null,
                onTap: () async {
                  await svc.markRead(n.id);
                  final route = n.route;
                  if (route == null) return;
                  final r = await svc.resolve(route);
                  if (!context.mounted) return;
                  if (r.missing) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('That item no longer exists.'),
                      ),
                    );
                  } else {
                    unawaited(context.push(r.route));
                  }
                },
              );
            },
          ),
        );
      },
    );
  }
}

class NotificationSettingsScreen extends ConsumerWidget {
  const NotificationSettingsScreen({super.key});

  Future<void> _pickTime(
    BuildContext context,
    int h,
    int m,
    Future<void> Function(int, int) save,
  ) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: h, minute: m),
    );
    if (t != null) await save(t.hour, t.minute);
  }

  String _t(BuildContext c, int h, int m) =>
      TimeOfDay(hour: h, minute: m).format(c);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(notificationSettingsProvider);
    final c = ref.read(notificationSettingsProvider.notifier);
    final gateway = ref.watch(notificationGatewayProvider);
    final p = s.prefs;
    final t = Theme.of(context).textTheme;
    Future<void> resync() async => ref.read(notificationSyncProvider)();

    return Scaffold(
      appBar: AppBar(title: const Text('Notification settings')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          SwitchListTile(
            title: const Text('System notifications'),
            subtitle: Text(
              gateway is NoopNotificationGateway
                  ? 'Not available on this platform. Reminders still appear inside the app.'
                  : 'Show reminders as notifications on this device.',
            ),
            value: s.systemEnabled,
            onChanged: gateway is NoopNotificationGateway
                ? null
                : (on) async {
                    if (on) {
                      await gateway.init();
                      final ok = await gateway.requestPermission();
                      if (!ok) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Permission was not granted. You can allow notifications in system settings.',
                              ),
                            ),
                          );
                        }
                        return;
                      }
                    }
                    await c.setSystemEnabled(on);
                    await resync();
                  },
          ),
          if (s.systemEnabled && gateway.available)
            FutureBuilder<bool>(
              future: gateway.permissionGranted(),
              builder: (context, snap) => snap.data == false
                  ? const ListTile(
                      leading: Icon(Icons.warning_amber_rounded),
                      title: Text('Notifications are blocked'),
                      subtitle: Text(
                        'Allow notifications for Expenso in your device '
                        'settings. Reminders still appear inside the app.',
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          const Divider(),
          Text('What to remind me about', style: t.titleMedium),
          for (final k in NotifKind.all)
            SwitchListTile(
              dense: true,
              title: Text(NotifKind.labels[k]!),
              value: p.isOn(k),
              onChanged: (v) async {
                await c.setKind(k, v);
                await resync();
              },
            ),
          const Divider(),
          ListTile(
            title: const Text('Reminder time'),
            subtitle: const Text(
              'When bill, renewal, deposit and goal reminders arrive',
            ),
            trailing: Text(_t(context, p.hour, p.minute)),
            onTap: () => _pickTime(context, p.hour, p.minute, (h, m) async {
              await c.setReminderTime(h, m);
              await resync();
            }),
          ),
          ListTile(
            title: const Text('Goal reminder lead time'),
            subtitle: const Text('Days before a savings goal deadline'),
            trailing: DropdownButton<int>(
              value: [1, 3, 7, 14, 30].contains(p.leadDays) ? p.leadDays : 3,
              items: [
                for (final d in [1, 3, 7, 14, 30])
                  DropdownMenuItem(
                    value: d,
                    child: Text('$d day${d == 1 ? '' : 's'}'),
                  ),
              ],
              onChanged: (v) async {
                await c.setLeadDays(v!);
                await resync();
              },
            ),
          ),
          SwitchListTile(
            title: const Text('Quiet hours'),
            subtitle: Text(
              p.quietOn
                  ? 'No system notifications from ${_t(context, p.quietStartMin ~/ 60, p.quietStartMin % 60)} '
                        'to ${_t(context, p.quietEndMin ~/ 60, p.quietEndMin % 60)}; they arrive afterwards.'
                  : 'Hold system notifications during set hours.',
            ),
            value: p.quietOn,
            onChanged: (v) async {
              await c.setQuiet(on: v);
              await resync();
            },
          ),
          if (p.quietOn) ...[
            ListTile(
              contentPadding: const EdgeInsets.only(left: 32, right: 16),
              title: const Text('Starts'),
              trailing: Text(
                _t(context, p.quietStartMin ~/ 60, p.quietStartMin % 60),
              ),
              onTap: () => _pickTime(
                context,
                p.quietStartMin ~/ 60,
                p.quietStartMin % 60,
                (h, m) async {
                  await c.setQuiet(on: true, startMin: h * 60 + m);
                  await resync();
                },
              ),
            ),
            ListTile(
              contentPadding: const EdgeInsets.only(left: 32, right: 16),
              title: const Text('Ends'),
              trailing: Text(
                _t(context, p.quietEndMin ~/ 60, p.quietEndMin % 60),
              ),
              onTap: () => _pickTime(
                context,
                p.quietEndMin ~/ 60,
                p.quietEndMin % 60,
                (h, m) async {
                  await c.setQuiet(on: true, endMin: h * 60 + m);
                  await resync();
                },
              ),
            ),
          ],
          const Divider(),
          ListTile(
            title: const Text('Weekly review day'),
            trailing: DropdownButton<int>(
              value: p.weeklyDay,
              items: [
                for (var d = 1; d <= 7; d++)
                  DropdownMenuItem(
                    value: d,
                    child: Text(DateFormat.EEEE().format(DateTime(2024, 1, d))),
                  ),
              ],
              onChanged: (v) async {
                await c.setWeekly(day: v);
                await resync();
              },
            ),
          ),
          ListTile(
            title: const Text('Weekly review time'),
            trailing: Text(_t(context, p.weeklyHour, p.weeklyMinute)),
            onTap: () =>
                _pickTime(context, p.weeklyHour, p.weeklyMinute, (h, m) async {
                  await c.setWeekly(hour: h, minute: m);
                  await resync();
                }),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Budget warnings, recurring items waiting and milestones are shown when they happen. '
            'Dated reminders are scheduled with your device and may arrive a few minutes late. '
            '${gateway.canSchedule ? '' : 'This platform cannot schedule future notifications, so dated reminders appear in the app when you open it.'}',
            style: t.bodySmall,
          ),
        ],
      ),
    );
  }
}
