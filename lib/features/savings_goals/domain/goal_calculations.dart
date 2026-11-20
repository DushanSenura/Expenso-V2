const _daysPerMonth = 30.4375;

/// Whole months (at least 1) left until [deadline]; null without a deadline.
int? monthsUntil(DateTime? deadline, DateTime now) {
  if (deadline == null) return null;
  if (!deadline.isAfter(now)) return 1;
  // Calendar months, counting a started partial month as a full one.
  var months = (deadline.year - now.year) * 12 + deadline.month - now.month;
  if (deadline.day > now.day) months += 1;
  return months.clamp(1, 100000);
}

/// Monthly saving needed to reach the target by the deadline (rounded up).
/// Null when there is no deadline or nothing remains.
int? requiredMonthly({
  required int target,
  required int saved,
  required DateTime? deadline,
  required DateTime now,
}) {
  final remaining = target - saved;
  final months = monthsUntil(deadline, now);
  if (months == null || remaining <= 0) return null;
  return (remaining + months - 1) ~/ months;
}

class GoalEntry {
  const GoalEntry(this.amountMinor, this.at);
  final int amountMinor;
  final DateTime at;
}

/// Average net monthly saving over the last [lookbackDays], or since the first
/// entry when the goal is younger than that.
int averageMonthly(
  Iterable<GoalEntry> entries,
  DateTime now, {
  int lookbackDays = 90,
}) {
  final list = entries.toList();
  if (list.isEmpty) return 0;
  final first = list.map((e) => e.at).reduce((a, b) => a.isBefore(b) ? a : b);
  final windowStart = now.subtract(Duration(days: lookbackDays));
  final start = first.isAfter(windowStart) ? first : windowStart;
  final days = now.difference(start).inDays.clamp(30, lookbackDays);
  final net = list
      .where((e) => !e.at.isBefore(start) && !e.at.isAfter(now))
      .fold<int>(0, (a, e) => a + e.amountMinor);
  return (net * _daysPerMonth / days).round();
}

/// Estimated completion date at the recent saving pace; null if the goal is
/// done, or the pace is zero or negative.
DateTime? estimatedCompletion({
  required int target,
  required int saved,
  required int monthlyPace,
  required DateTime now,
}) {
  final remaining = target - saved;
  if (remaining <= 0 || monthlyPace <= 0) return null;
  final months = remaining / monthlyPace;
  return now.add(Duration(days: (months * _daysPerMonth).ceil()));
}

const milestonePercents = [25, 50, 75, 100];

List<({int percent, bool reached})> milestones(int target, int saved) => [
  for (final p in milestonePercents)
    (percent: p, reached: target > 0 && saved * 100 >= target * p),
];

/// Plain-language, deterministic suggestion for a goal.
String recommendationFor({
  required int target,
  required int saved,
  required DateTime? deadline,
  required int monthlyPace,
  required DateTime now,
  required String Function(int minor) fmt,
}) {
  if (saved >= target) return 'Goal reached. Well done!';
  final need = requiredMonthly(
    target: target,
    saved: saved,
    deadline: deadline,
    now: now,
  );
  if (deadline != null && deadline.isBefore(now)) {
    return 'The deadline has passed. Consider moving it or topping up ${fmt(target - saved)}.';
  }
  if (need == null) {
    return monthlyPace > 0
        ? 'You are saving about ${fmt(monthlyPace)} per month. Add a deadline for a monthly target.'
        : 'Make a first contribution to start tracking your pace.';
  }
  if (monthlyPace >= need) {
    return 'On track: you save about ${fmt(monthlyPace)} per month and need ${fmt(need)}.';
  }
  return 'Aim for ${fmt(need)} per month to hit the deadline'
      '${monthlyPace > 0 ? ' (you are averaging ${fmt(monthlyPace)})' : ''}.';
}
