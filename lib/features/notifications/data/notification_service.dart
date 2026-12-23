import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/utils/ids.dart';
import '../../accounts/data/account_repository.dart';
import '../../budgets/data/budget_repository.dart';
import '../../budgets/domain/budget_calculations.dart';
import '../../profile/data/profile_repository.dart';
import '../../savings_goals/data/goal_repository.dart';
import '../application/notification_settings.dart';
import '../domain/notification_planner.dart';
import '../domain/notification_payload.dart';
import 'notification_gateway.dart';

/// Where a tapped notification leads. [missing] means the thing it was about
/// no longer exists, so the notification centre is opened instead.
class ResolvedRoute {
  const ResolvedRoute(this.route, {this.missing = false});
  final String route;
  final bool missing;
}

class SyncResult {
  const SyncResult({required this.created, required this.scheduled});
  final int created;
  final int scheduled;
}

/// Keeps the in-app notification centre and the OS reminders in step with
/// the data. Safe to run as often as needed: every entry has a unique key.
class NotificationService {
  NotificationService(this._db, this._gateway);
  final AppDatabase _db;
  final NotificationGateway _gateway;

  /// OS limits (iOS keeps at most 64 pending); stay below.
  static const maxScheduled = 60;

  /// Due reminders older than this are not turned into new entries, so the
  /// first run on an old database does not flood the centre.
  static const staleAfter = Duration(days: 7);

  Future<List<PlannedNotification>> _plan(
    NotificationPrefs prefs,
    String currencyCode,
    int weekStartDay,
    BudgetThresholds th,
    DateTime now,
  ) async {
    final bills = await _db.select(_db.bills).get();
    final subs = await _db.select(_db.subscriptions).get();
    final fds = await _db.select(_db.fixedDeposits).get();
    final goals = await GoalRepository(
      _db,
      AccountRepository(_db),
    ).watchAll().first;
    final budgets = await BudgetRepository(
      _db,
    ).watchProgress(weekStartDay: weekStartDay).first;
    final pending = await (_db.select(
      _db.recurringOccurrences,
    )..where((o) => o.status.equals('pending'))).get();
    final rules = {
      for (final r in await _db.select(_db.recurringRules).get()) r.id: r,
    };
    return planNotifications(
      now: now,
      prefs: prefs,
      currencyCode: currencyCode,
      weekStartDay: weekStartDay,
      bills: bills,
      subscriptions: subs,
      deposits: fds,
      goals: [
        for (final g in goals)
          if (!g.goal.isArchived)
            GoalNote(
              id: g.goal.id,
              name: g.goal.name,
              saved: g.savedMinor,
              target: g.goal.targetMinor,
              deadline: g.goal.deadline,
            ),
      ],
      budgets: [
        for (final b in budgets)
          BudgetNote(
            id: b.plan.id,
            name: b.plan.name,
            windowStart: b.window.from,
            ratio: b.ratio,
            alertsEnabled: b.plan.alertsEnabled,
            cautionAt: th.caution,
            criticalAt: th.critical,
          ),
      ],
      pending: [
        for (final o in pending)
          PendingOccurrenceNote(
            o.id,
            rules[o.ruleId]?.name ?? 'Recurring item',
            o.dueDate,
          ),
      ],
    );
  }

  Future<SyncResult> sync({
    required NotificationPrefs prefs,
    required bool systemEnabled,
    required String currencyCode,
    int weekStartDay = DateTime.monday,
    BudgetThresholds thresholds = const BudgetThresholds(),
    DateTime? now,
  }) async {
    final clock = now ?? DateTime.now();
    final plan = await _plan(
      prefs,
      currencyCode,
      weekStartDay,
      thresholds,
      clock,
    );

    // 1. Reminders that have come due become in-app entries (once each).
    var created = 0;
    for (final n in plan.where(
      (n) =>
          !n.fireAt.isAfter(clock) && clock.difference(n.fireAt) <= staleAfter,
    )) {
      final inserted = await _db.transaction(() async {
        final exists = await (_db.select(
          _db.appNotifications,
        )..where((x) => x.dedupeKey.equals(n.dedupeKey))).getSingleOrNull();
        if (exists != null) return false;
        await _db
            .into(_db.appNotifications)
            .insert(
              AppNotificationsCompanion.insert(
                id: newId(),
                dedupeKey: n.dedupeKey,
                kind: n.kind,
                title: n.title,
                body: n.body,
                route: Value(n.route),
                createdAt: clock,
              ),
            );
        return true;
      });
      if (!inserted) continue;
      created++;
      // Condition-based items cannot be scheduled ahead, so raise them now.
      if (n.stateBased && systemEnabled && _gateway.available) {
        await _gateway.showNow(
          id: notificationIdFor(n.dedupeKey),
          title: n.title,
          body: n.body,
          payload: _payload(n),
        );
      }
    }

    // 2. Future dated reminders go to the OS, outside quiet hours.
    var scheduled = 0;
    if (_gateway.available) await _gateway.cancelPending();
    if (systemEnabled && _gateway.available && _gateway.canSchedule) {
      final future =
          plan
              .where((n) => !n.stateBased && n.fireAt.isAfter(clock))
              .map((n) => (n, applyQuietHours(n.fireAt, prefs)))
              .toList()
            ..sort((a, b) => a.$2.compareTo(b.$2));
      final used = <int>{};
      for (final (n, at) in future.take(maxScheduled)) {
        final id = uniqueNotificationId(n.dedupeKey, used);
        await _gateway.schedule(
          id: id,
          title: n.title,
          body: n.body,
          at: at,
          payload: _payload(n),
        );
        scheduled++;
      }
    }
    return SyncResult(created: created, scheduled: scheduled);
  }

  static String? _payload(PlannedNotification n) => n.route == null
      ? null
      : NotificationPayload(route: n.route!, key: n.dedupeKey).encode();

  // ------------------------------------------------- opening a notification

  /// Decides where a tapped notification should go. A destination whose
  /// record has been deleted (or a route the app does not know) falls back
  /// to the notification centre, flagged as [ResolvedRoute.missing].
  Future<ResolvedRoute> resolve(String route) async {
    final t = NotificationTarget.parse(route);
    if (t == null) return const ResolvedRoute('/notifications', missing: true);
    final id = t.id;
    if (id == null) return ResolvedRoute(route);
    final found = switch (t.kind) {
      TargetKind.bill => await (_db.select(
        _db.bills,
      )..where((x) => x.id.equals(id))).get(),
      TargetKind.subscription => await (_db.select(
        _db.subscriptions,
      )..where((x) => x.id.equals(id))).get(),
      TargetKind.fixedDeposit => await (_db.select(
        _db.fixedDeposits,
      )..where((x) => x.id.equals(id))).get(),
      TargetKind.goal => await (_db.select(
        _db.savingsGoals,
      )..where((x) => x.id.equals(id))).get(),
      TargetKind.budget => await (_db.select(
        _db.budgetPlans,
      )..where((x) => x.id.equals(id))).get(),
      TargetKind.none => const <Object>[],
    };
    return found.isEmpty
        ? const ResolvedRoute('/notifications', missing: true)
        : ResolvedRoute(route);
  }

  /// Marks the in-app entry with this dedupe key as read (no-op if there is
  /// none yet or it is already read).
  Future<void> markReadByKey(String key) =>
      (_db.update(_db.appNotifications)
            ..where((n) => n.dedupeKey.equals(key) & n.readAt.isNull()))
          .write(AppNotificationsCompanion(readAt: Value(DateTime.now())));

  // ------------------------------------------------------------ the centre

  Stream<List<AppNotification>> watchAll() =>
      (_db.select(_db.appNotifications)
            ..orderBy([(n) => OrderingTerm.desc(n.createdAt)])
            ..limit(200))
          .watch();

  Stream<int> watchUnreadCount() {
    final c = _db.appNotifications.id.count();
    return (_db.selectOnly(_db.appNotifications)
          ..addColumns([c])
          ..where(_db.appNotifications.readAt.isNull()))
        .map((r) => r.read(c) ?? 0)
        .watchSingle();
  }

  Future<void> markRead(String id) =>
      (_db.update(_db.appNotifications)
            ..where((n) => n.id.equals(id) & n.readAt.isNull()))
          .write(AppNotificationsCompanion(readAt: Value(DateTime.now())));

  Future<void> markAllRead() =>
      (_db.update(_db.appNotifications)..where((n) => n.readAt.isNull())).write(
        AppNotificationsCompanion(readAt: Value(DateTime.now())),
      );

  /// Deletes entries older than [keepDays]. Recent entries are kept even
  /// when read, because their unique key is what prevents the same reminder
  /// from being created again.
  Future<void> prune({int keepDays = 90}) =>
      (_db.delete(_db.appNotifications)..where(
            (n) => n.createdAt.isSmallerThanValue(
              DateTime.now().subtract(Duration(days: keepDays)),
            ),
          ))
          .go();
}

final notificationServiceProvider = Provider(
  (ref) => NotificationService(
    ref.watch(appDatabaseProvider),
    ref.watch(notificationGatewayProvider),
  ),
);

final appNotificationsProvider = StreamProvider<List<AppNotification>>(
  (ref) => ref.watch(notificationServiceProvider).watchAll(),
);

final unreadNotificationsProvider = StreamProvider<int>(
  (ref) => ref.watch(notificationServiceProvider).watchUnreadCount(),
);

/// Runs a sync with the current settings, thresholds and profile.
final notificationSyncProvider = Provider<Future<SyncResult> Function()>((ref) {
  return () async {
    final s = ref.read(notificationSettingsProvider);
    final gateway = ref.read(notificationGatewayProvider);
    // The device zone may have changed since the last run.
    await gateway.refreshTimeZone();
    // The user can revoke the permission in system settings behind our back.
    final allowed = s.systemEnabled && await gateway.permissionGranted();
    // Read the profile straight from the repository: a provider nobody is
    // listening to may never emit, which would stall a launch-time sync.
    final profile = await ref
        .read(profileRepositoryProvider)
        .watchProfile()
        .first;
    return ref
        .read(notificationServiceProvider)
        .sync(
          prefs: s.prefs,
          systemEnabled: allowed,
          currencyCode: profile?.currencyCode ?? 'LKR',
          weekStartDay: profile?.weekStartDay ?? DateTime.monday,
          thresholds: ref.read(budgetThresholdsProvider),
        );
  };
});

/// Keeps OS reminders in step with the data while the app is open: when bills,
/// subscriptions, goals, budgets, recurring items or transactions change, the
/// plan is rebuilt shortly afterwards, so a reminder for something just paid,
/// edited or deleted is cancelled instead of firing later.
final notificationAutoSyncDelayProvider = Provider<Duration>(
  (_) => const Duration(seconds: 3),
);

final notificationAutoSyncProvider = Provider<void>((ref) {
  final delay = ref.watch(notificationAutoSyncDelayProvider);
  final db = ref.watch(appDatabaseProvider);
  Timer? debounce;
  final sub = db
      .tableUpdates(
        TableUpdateQuery.onAllTables([
          db.bills,
          db.subscriptions,
          db.fixedDeposits,
          db.savingsGoals,
          db.goalContributions,
          db.budgetPlans,
          db.recurringRules,
          db.recurringOccurrences,
          db.transactions,
        ]),
      )
      .listen((_) {
        debounce?.cancel();
        debounce = Timer(delay, () {
          unawaited(
            ref
                .read(notificationSyncProvider)()
                .then((_) {})
                .catchError((Object _) {}),
          );
        });
      });
  ref.onDispose(() {
    debounce?.cancel();
    sub.cancel();
  });
});
