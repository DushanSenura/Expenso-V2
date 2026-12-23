import 'dart:math' as math;

import '../../../core/database/app_database.dart';
import '../../dashboard/domain/dashboard_calculations.dart';

class PeriodSummary {
  const PeriodSummary({
    required this.income,
    required this.expense,
    required this.days,
    required this.count,
  });
  final int income;
  final int expense;

  /// Days elapsed in the window (never beyond today).
  final int days;
  final int count;

  int get net => income - expense;

  /// Share of income kept; null when there was no income to measure against.
  double? get savingsRate => income <= 0 ? null : net / income;
  int get avgDailySpend => days <= 0 ? 0 : (expense / days).round();
}

/// Totals for [from]..[to]. Transfers are ignored. Average daily spending
/// uses only days that have actually happened.
PeriodSummary summarizePeriod(
  Iterable<Transaction> txs,
  DateTime from,
  DateTime to, {
  required DateTime now,
}) {
  final t = totalsOf(txs);
  final last = to.isAfter(now) ? now : to;
  final days = last.isBefore(from) ? 0 : daysInclusive(from, last);
  return PeriodSummary(
    income: t.income,
    expense: t.expense,
    days: days,
    count: txs.where((x) => x.type != 'transfer').length,
  );
}

int daysInclusive(DateTime from, DateTime to) =>
    DateTime.utc(
      to.year,
      to.month,
      to.day,
    ).difference(DateTime.utc(from.year, from.month, from.day)).inDays +
    1;

class MerchantStat {
  const MerchantStat(this.name, this.total, this.count);
  final String name;
  final int total;
  final int count;
}

/// Expense totals per merchant (case-insensitive), largest first. Amounts in
/// different currencies are never added: pass [currencyCode] to total one.
List<MerchantStat> merchantTotals(
  Iterable<Transaction> txs, {
  int limit = 10,
  String? currencyCode,
}) {
  final totals = <String, int>{};
  final counts = <String, int>{};
  final display = <String, String>{};
  for (final t in txs.where(
    (t) =>
        t.type == 'expense' &&
        (currencyCode == null || t.currencyCode == currencyCode),
  )) {
    final m = t.merchant?.trim();
    if (m == null || m.isEmpty) continue;
    final key = m.toLowerCase();
    display.putIfAbsent(key, () => m);
    totals[key] = (totals[key] ?? 0) + t.amountMinor;
    counts[key] = (counts[key] ?? 0) + 1;
  }
  final out = [
    for (final k in totals.keys)
      MerchantStat(display[k]!, totals[k]!, counts[k]!),
  ]..sort((a, b) => b.total.compareTo(a.total));
  return out.take(limit).toList();
}

class WeekdaySplit {
  const WeekdaySplit({
    required this.weekdayTotal,
    required this.weekendTotal,
    required this.weekdayDays,
    required this.weekendDays,
  });
  final int weekdayTotal;
  final int weekendTotal;
  final int weekdayDays;
  final int weekendDays;
  int get weekdayAvg =>
      weekdayDays == 0 ? 0 : (weekdayTotal / weekdayDays).round();
  int get weekendAvg =>
      weekendDays == 0 ? 0 : (weekendTotal / weekendDays).round();
}

/// Weekday (Mon-Fri) versus weekend (Sat-Sun) spending, with per-day
/// averages so unequal day counts do not skew the comparison.
WeekdaySplit weekdayWeekend(
  Iterable<Transaction> txs,
  DateTime from,
  DateTime to, {
  required DateTime now,
}) {
  var wd = 0, we = 0, wdDays = 0, weDays = 0;
  final last = to.isAfter(now) ? startOfDay(now) : startOfDay(to);
  for (
    var d = startOfDay(from);
    !d.isAfter(last);
    d = DateTime(d.year, d.month, d.day + 1)
  ) {
    if (d.weekday >= DateTime.saturday) {
      weDays++;
    } else {
      wdDays++;
    }
  }
  for (final t in txs.where((t) => t.type == 'expense')) {
    if (t.occurredAt.isBefore(from) || t.occurredAt.isAfter(to)) continue;
    if (t.occurredAt.weekday >= DateTime.saturday) {
      we += t.amountMinor;
    } else {
      wd += t.amountMinor;
    }
  }
  return WeekdaySplit(
    weekdayTotal: wd,
    weekendTotal: we,
    weekdayDays: wdDays,
    weekendDays: weDays,
  );
}

class Spike {
  const Spike(this.day, this.amount, this.average);
  final DateTime day;
  final int amount;
  final int average;
}

/// Days whose spending is far above the norm: more than [sigma] standard
/// deviations over the daily mean and at least double it. Needs at least
/// [minDays] days of history to avoid noise.
List<Spike> spendingSpikes(
  Iterable<Transaction> txs,
  DateTime from,
  DateTime to, {
  required DateTime now,
  int minDays = 14,
  double sigma = 2,
}) {
  final last = to.isAfter(now) ? startOfDay(now) : startOfDay(to);
  final start = startOfDay(from);
  if (last.isBefore(start)) return const [];
  final byDay = <DateTime, int>{};
  for (
    var d = start;
    !d.isAfter(last);
    d = DateTime(d.year, d.month, d.day + 1)
  ) {
    byDay[d] = 0;
  }
  for (final t in txs.where((t) => t.type == 'expense')) {
    final k = startOfDay(t.occurredAt);
    if (byDay.containsKey(k)) byDay[k] = byDay[k]! + t.amountMinor;
  }
  if (byDay.length < minDays) return const [];
  final values = byDay.values.toList();
  final mean = values.fold<int>(0, (a, b) => a + b) / values.length;
  final variance =
      values.fold<double>(0, (a, v) => a + (v - mean) * (v - mean)) /
      values.length;
  final sd = math.sqrt(variance);
  final threshold = math.max(mean + sigma * sd, mean * 2);
  return [
    for (final e in byDay.entries)
      if (e.value > threshold && e.value > 0)
        Spike(e.key, e.value, mean.round()),
  ]..sort((a, b) => b.amount.compareTo(a.amount));
}

class CategoryChange {
  const CategoryChange(this.categoryId, this.current, this.previous);
  final String categoryId;
  final int current;
  final int previous;
  int get delta => current - previous;

  /// Relative change; null when there was nothing before.
  double? get change => previous == 0 ? null : delta / previous;
}

List<CategoryChange> compareCategories(
  List<CategorySlice> current,
  List<CategorySlice> previous,
) {
  final cur = {for (final s in current) s.categoryId: s.amountMinor};
  final prev = {for (final s in previous) s.categoryId: s.amountMinor};
  final ids = {...cur.keys, ...prev.keys};
  return [for (final id in ids) CategoryChange(id, cur[id] ?? 0, prev[id] ?? 0)]
    ..sort((a, b) => b.delta.abs().compareTo(a.delta.abs()));
}

class MonthPoint {
  MonthPoint(this.month);
  final DateTime month;
  int income = 0;
  int expense = 0;
  int get net => income - expense;
}

/// One bucket per calendar month from [from]'s month to [to]'s month.
List<MonthPoint> monthlyTrend(
  Iterable<Transaction> txs,
  DateTime from,
  DateTime to,
) {
  final points = <DateTime, MonthPoint>{};
  var m = DateTime(from.year, from.month, 1);
  final end = DateTime(to.year, to.month, 1);
  while (!m.isAfter(end)) {
    points[m] = MonthPoint(m);
    m = DateTime(m.year, m.month + 1, 1);
  }
  for (final t in txs) {
    final p = points[DateTime(t.occurredAt.year, t.occurredAt.month, 1)];
    if (p == null) continue;
    if (t.type == 'income') {
      p.income += t.amountMinor;
    } else if (t.type == 'expense') {
      p.expense += t.amountMinor;
    }
  }
  return points.values.toList();
}
