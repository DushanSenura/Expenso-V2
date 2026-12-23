import '../../../core/database/app_database.dart';
import '../../../core/money/money.dart';
import '../../dashboard/domain/dashboard_calculations.dart';
import '../../recurring_transactions/domain/recurrence.dart' show daysBetween;
import '../../savings_goals/domain/goal_calculations.dart';

class NotifKind {
  const NotifKind._();
  static const budget = 'budget';
  static const bill = 'bill';
  static const subscription = 'subscription';
  static const deposit = 'fixed_deposit';
  static const goal = 'goal';
  static const weekly = 'weekly';
  static const recurring = 'recurring';
  static const milestone = 'milestone';

  static const all = [
    budget,
    bill,
    subscription,
    deposit,
    goal,
    weekly,
    recurring,
    milestone,
  ];

  static const labels = {
    budget: 'Budget warnings',
    bill: 'Bill reminders',
    subscription: 'Subscription renewals',
    deposit: 'Fixed deposit maturity',
    goal: 'Savings goal reminders',
    weekly: 'Weekly finance review',
    recurring: 'Recurring transaction events',
    milestone: 'Financial milestones',
  };
}

class NotificationPrefs {
  const NotificationPrefs({
    this.enabled = const {},
    this.hour = 9,
    this.minute = 0,
    this.leadDays = 3,
    this.quietOn = false,
    this.quietStartMin = 22 * 60,
    this.quietEndMin = 7 * 60,
    this.weeklyDay = DateTime.sunday,
    this.weeklyHour = 18,
    this.weeklyMinute = 0,
  });

  /// Missing kinds count as enabled.
  final Map<String, bool> enabled;
  final int hour;
  final int minute;

  /// Days before a goal deadline to remind.
  final int leadDays;
  final bool quietOn;
  final int quietStartMin;
  final int quietEndMin;
  final int weeklyDay;
  final int weeklyHour;
  final int weeklyMinute;

  bool isOn(String kind) => enabled[kind] ?? true;
}

/// A reminder the app wants to show: either already due, or in the future.
class PlannedNotification {
  const PlannedNotification({
    required this.dedupeKey,
    required this.kind,
    required this.title,
    required this.body,
    required this.fireAt,
    this.route,
    this.stateBased = false,
  });

  /// Stable identity: the same real-world reminder always has the same key.
  final String dedupeKey;
  final String kind;
  final String title;
  final String body;
  final DateTime fireAt;
  final String? route;

  /// Derived from current state (budget level, pending items) rather than a
  /// calendar date. These cannot be scheduled ahead, only raised when they
  /// become true.
  final bool stateBased;
}

class BudgetNote {
  const BudgetNote({
    required this.id,
    required this.name,
    required this.windowStart,
    required this.ratio,
    required this.alertsEnabled,
    this.cautionAt = 0.7,
    this.criticalAt = 0.9,
  });
  final String id;
  final String name;
  final DateTime windowStart;
  final double ratio;
  final bool alertsEnabled;
  final double cautionAt;
  final double criticalAt;
}

class GoalNote {
  const GoalNote({
    required this.id,
    required this.name,
    required this.saved,
    required this.target,
    required this.deadline,
  });
  final String id;
  final String name;
  final int saved;
  final int target;
  final DateTime? deadline;
}

class PendingOccurrenceNote {
  const PendingOccurrenceNote(this.id, this.ruleName, this.dueDate);
  final String id;
  final String ruleName;
  final DateTime dueDate;
}

DateTime _at(DateTime day, int hour, int minute) =>
    DateTime(day.year, day.month, day.day, hour, minute);

String _d(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _when(int daysAway) => daysAway <= 0
    ? 'today'
    : daysAway == 1
    ? 'tomorrow'
    : 'in $daysAway days';

/// Moves [t] out of the quiet window to its end. Quiet hours may wrap past
/// midnight (e.g. 22:00-07:00).
DateTime applyQuietHours(DateTime t, NotificationPrefs p) {
  if (!p.quietOn || p.quietStartMin == p.quietEndMin) return t;
  final m = t.hour * 60 + t.minute;
  final s = p.quietStartMin;
  final e = p.quietEndMin;
  final inside = s < e ? (m >= s && m < e) : (m >= s || m < e);
  if (!inside) return t;
  final endToday = _at(t, e ~/ 60, e % 60);
  if (s < e || m < e) return endToday;
  return endToday.add(
    const Duration(days: 1),
  ); // evening part of a wrapped window
}

/// Deterministic list of every reminder the app should know about right now.
/// Pure: the same data and clock always give the same plan.
List<PlannedNotification> planNotifications({
  required DateTime now,
  required NotificationPrefs prefs,
  required String currencyCode,
  required Iterable<Bill> bills,
  required Iterable<Subscription> subscriptions,
  required Iterable<FixedDeposit> deposits,
  required Iterable<GoalNote> goals,
  required Iterable<BudgetNote> budgets,
  required Iterable<PendingOccurrenceNote> pending,
  int weekStartDay = DateTime.monday,
}) {
  final out = <PlannedNotification>[];
  String money(int minor, String code) =>
      Money(minor, Currency.byCode(code)).format();
  final today = startOfDay(now);

  void add(PlannedNotification n) {
    if (prefs.isOn(n.kind)) out.add(n);
  }

  for (final b in bills.where((b) => !b.isArchived && b.nextDue != null)) {
    final due = startOfDay(b.nextDue!);
    final remindOn = DateTime(due.year, due.month, due.day - b.reminderDays);
    // A due date that has already passed is covered by the overdue notice.
    if (!due.isBefore(today)) {
      add(
        PlannedNotification(
          dedupeKey: 'bill:${b.id}:${_d(due)}',
          kind: NotifKind.bill,
          title: 'Bill due ${_when(daysBetween(remindOn, due))}: ${b.name}',
          body:
              '${b.name} (${money(b.amountMinor, b.currencyCode)}) is due on ${_d(due)}.',
          fireAt: _at(remindOn, prefs.hour, prefs.minute),
          route: '/bills/${b.id}',
        ),
      );
    }
    add(
      PlannedNotification(
        dedupeKey: 'bill-overdue:${b.id}:${_d(due)}',
        kind: NotifKind.bill,
        title: 'Overdue: ${b.name}',
        body:
            '${b.name} (${money(b.amountMinor, b.currencyCode)}) was due on ${_d(due)} and is not marked paid.',
        fireAt: _at(
          DateTime(due.year, due.month, due.day + 1),
          prefs.hour,
          prefs.minute,
        ),
        route: '/bills/${b.id}',
      ),
    );
  }

  for (final s in subscriptions.where((s) => s.isActive)) {
    final due = startOfDay(s.nextRenewal);
    final remindOn = DateTime(due.year, due.month, due.day - s.reminderDays);
    if (!due.isBefore(today)) {
      add(
        PlannedNotification(
          dedupeKey: 'sub:${s.id}:${_d(due)}',
          kind: NotifKind.subscription,
          title: '${s.name} renews ${_when(daysBetween(remindOn, due))}',
          body:
              '${s.name} will charge ${money(s.amountMinor, s.currencyCode)} on ${_d(due)}.',
          fireAt: _at(remindOn, prefs.hour, prefs.minute),
          route: '/subscriptions/${s.id}',
        ),
      );
    }
  }

  for (final f in deposits.where((f) => f.status == 'active')) {
    final due = startOfDay(f.maturityDate);
    final remindOn = DateTime(due.year, due.month, due.day - f.reminderDays);
    if (!due.isBefore(today)) {
      add(
        PlannedNotification(
          dedupeKey: 'fd:${f.id}',
          kind: NotifKind.deposit,
          title: 'Fixed deposit maturing ${_when(daysBetween(remindOn, due))}',
          body:
              'Your ${f.institution} deposit of ${money(f.principalMinor, f.currencyCode)} matures on ${_d(due)}.',
          fireAt: _at(remindOn, prefs.hour, prefs.minute),
          route: '/fixed-deposits/${f.id}',
        ),
      );
    }
  }

  for (final g in goals.where(
    (g) => g.deadline != null && g.saved < g.target,
  )) {
    final due = startOfDay(g.deadline!);
    final remindOn = DateTime(due.year, due.month, due.day - prefs.leadDays);
    if (!due.isBefore(today)) {
      add(
        PlannedNotification(
          dedupeKey: 'goal:${g.id}:${_d(due)}',
          kind: NotifKind.goal,
          title: '${g.name} deadline ${_when(daysBetween(remindOn, due))}',
          body:
              '${money(g.target - g.saved, currencyCode)} still to save for ${g.name} by ${_d(due)}.',
          fireAt: _at(remindOn, prefs.hour, prefs.minute),
          route: '/goals/${g.id}',
        ),
      );
    }
  }

  // Milestones: only the highest one reached, so enabling the feature on an
  // old goal does not replay every earlier step.
  for (final g in goals.where((g) => g.target > 0 && g.saved > 0)) {
    final reached = milestones(
      g.target,
      g.saved,
    ).where((m) => m.reached).map((m) => m.percent);
    if (reached.isEmpty) continue;
    final pct = reached.reduce((a, b) => a > b ? a : b);
    add(
      PlannedNotification(
        dedupeKey: 'milestone:${g.id}:$pct',
        kind: NotifKind.milestone,
        title: pct >= 100
            ? 'Goal reached: ${g.name}'
            : '${g.name} is $pct% funded',
        body: pct >= 100
            ? 'You have saved the full ${money(g.target, currencyCode)} for ${g.name}.'
            : 'You have saved ${money(g.saved, currencyCode)} of ${money(g.target, currencyCode)}.',
        fireAt: now,
        route: '/goals/${g.id}',
        stateBased: true,
      ),
    );
  }

  for (final b in budgets.where((b) => b.alertsEnabled)) {
    String? level;
    if (b.ratio >= 1) {
      level = 'exceeded';
    } else if (b.ratio >= b.criticalAt) {
      level = 'critical';
    } else if (b.ratio >= b.cautionAt) {
      level = 'caution';
    }
    if (level == null) continue;
    add(
      PlannedNotification(
        dedupeKey: 'budget:${b.id}:${_d(b.windowStart)}:$level',
        kind: NotifKind.budget,
        title: level == 'exceeded'
            ? '${b.name} budget exceeded'
            : '${b.name} budget at ${(b.ratio * 100).round()}%',
        body: level == 'exceeded'
            ? 'You have gone over your ${b.name} budget.'
            : 'Your ${b.name} budget has reached ${(b.ratio * 100).round()}%.',
        fireAt: now,
        route: '/budgets/${b.id}',
        stateBased: true,
      ),
    );
  }

  for (final p in pending) {
    add(
      PlannedNotification(
        dedupeKey: 'recurring:${p.id}',
        kind: NotifKind.recurring,
        title: 'Recurring item waiting: ${p.ruleName}',
        body: '${p.ruleName} was due on ${_d(p.dueDate)}. Confirm or skip it.',
        fireAt: now,
        route: '/recurring',
        stateBased: true,
      ),
    );
  }

  // Weekly review: the most recent slot (already due) and the next one.
  if (prefs.isOn(NotifKind.weekly)) {
    DateTime slot(DateTime day) =>
        _at(day, prefs.weeklyHour, prefs.weeklyMinute);
    var day = today;
    while (day.weekday != prefs.weeklyDay) {
      day = DateTime(day.year, day.month, day.day + 1);
    }
    var next = slot(day);
    if (!next.isAfter(now)) {
      next = slot(DateTime(day.year, day.month, day.day + 7));
    }
    final last = DateTime(
      next.year,
      next.month,
      next.day - 7,
      next.hour,
      next.minute,
    );
    for (final at in [last, next]) {
      final weekStart = bucketStart(
        DateTime(at.year, at.month, at.day - 1),
        Granularity.week,
        weekStartDay,
      );
      out.add(
        PlannedNotification(
          dedupeKey: 'weekly:${_d(weekStart)}',
          kind: NotifKind.weekly,
          title: 'Your weekly finance review is ready',
          body:
              'See how last week went: income, spending, budgets and what is coming up.',
          fireAt: at,
          route: '/reports/weekly',
        ),
      );
    }
  }

  out.sort((a, b) => a.fireAt.compareTo(b.fireAt));
  return out;
}

/// Stable positive 31-bit id for an OS notification, from its dedupe key.
int notificationIdFor(String key) {
  var h = 0x811c9dc5;
  for (final c in key.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0x7fffffff;
  }
  return h == 0 ? 1 : h;
}

/// [notificationIdFor] for [key], moved to the next free id if another
/// notification in the same batch already took it (a hash collision would
/// otherwise make the second reminder silently replace the first).
int uniqueNotificationId(String key, Set<int> used) {
  var id = notificationIdFor(key);
  while (!used.add(id)) {
    id = id >= 0x7fffffff ? 1 : id + 1;
  }
  return id;
}
