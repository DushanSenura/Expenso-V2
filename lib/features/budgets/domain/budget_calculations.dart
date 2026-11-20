import '../../dashboard/domain/dashboard_calculations.dart';

enum BudgetPeriod {
  daily('Daily'),
  weekly('Weekly'),
  monthly('Monthly'),
  custom('Custom');

  const BudgetPeriod(this.label);
  final String label;

  static BudgetPeriod parse(String s) =>
      values.firstWhere((p) => p.name == s, orElse: () => monthly);
}

/// Window of the period that contains [now]. For custom budgets the stored
/// [start]/[end] are used as given.
DateWindow budgetWindow(
  BudgetPeriod p,
  DateTime now, {
  DateTime? start,
  DateTime? end,
  int weekStartDay = DateTime.monday,
}) {
  switch (p) {
    case BudgetPeriod.daily:
      return (from: startOfDay(now), to: endOfDay(now));
    case BudgetPeriod.weekly:
      final from = bucketStart(now, Granularity.week, weekStartDay);
      return (
        from: from,
        to: endOfDay(DateTime(from.year, from.month, from.day + 6)),
      );
    case BudgetPeriod.monthly:
      return monthWindow(now);
    case BudgetPeriod.custom:
      return (
        from: startOfDay(start ?? now),
        to: endOfDay(end ?? start ?? now),
      );
  }
}

/// The recurring period immediately before the one containing [now];
/// null for custom budgets, which do not recur.
DateWindow? previousBudgetWindow(
  BudgetPeriod p,
  DateWindow current, {
  int weekStartDay = DateTime.monday,
}) {
  final before = current.from.subtract(const Duration(days: 1));
  return switch (p) {
    BudgetPeriod.custom => null,
    _ => budgetWindow(p, before, weekStartDay: weekStartDay),
  };
}

enum BudgetStatus {
  healthy('Healthy'),
  caution('Caution'),
  critical('Critical'),
  exceeded('Exceeded');

  const BudgetStatus(this.label);
  final String label;
}

class BudgetThresholds {
  const BudgetThresholds({this.caution = 0.70, this.critical = 0.90});
  final double caution;
  final double critical;

  bool get valid => caution > 0 && caution < critical && critical < 1;
}

/// 0-69% healthy, 70-89% caution, 90-99% critical, 100%+ exceeded (defaults).
BudgetStatus statusFor(int spent, int limit, BudgetThresholds t) {
  if (limit <= 0) return BudgetStatus.healthy;
  final r = spent / limit;
  if (r >= 1) return BudgetStatus.exceeded;
  if (r >= t.critical) return BudgetStatus.critical;
  if (r >= t.caution) return BudgetStatus.caution;
  return BudgetStatus.healthy;
}

class BudgetForecast {
  const BudgetForecast(this.projectedMinor, this.willExceed);
  final int projectedMinor;
  final bool willExceed;
}

/// Linear run-rate projection of spending at the end of the period. It is an
/// estimate, not a guarantee. Returns null when it would be meaningless:
/// daily budgets, a finished or not-yet-started period, or under 2 days of
/// data in a longer period.
BudgetForecast? forecastFor({
  required BudgetPeriod period,
  required int spent,
  required int limit,
  required DateWindow window,
  required DateTime now,
}) {
  if (period == BudgetPeriod.daily) return null;
  if (now.isBefore(window.from) || now.isAfter(window.to)) return null;
  final total = window.to.difference(window.from).inDays + 1;
  final elapsed = (startOfDay(now).difference(window.from).inDays + 1).clamp(
    1,
    total,
  );
  if (total > 2 && elapsed < 2) return null;
  final projected = (spent * total / elapsed).round();
  return BudgetForecast(projected, projected > limit);
}

/// Spending that remains available per day for the rest of the period
/// (including today); 0 when over budget or the period has ended.
int dailyAllowance({
  required int spent,
  required int limit,
  required DateWindow window,
  required DateTime now,
}) {
  final left = limit - spent;
  if (left <= 0 || now.isAfter(window.to)) return 0;
  final daysLeft = window.to.difference(startOfDay(now)).inDays + 1;
  return left ~/ daysLeft.clamp(1, 100000);
}
