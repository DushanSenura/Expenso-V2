import '../../../core/database/app_database.dart';

enum CashFlowRange {
  days7('7 days'),
  days30('30 days'),
  months3('3 months'),
  months6('6 months'),
  year1('1 year'),
  custom('Custom');

  const CashFlowRange(this.label);
  final String label;
}

typedef DateWindow = ({DateTime from, DateTime to});

DateTime endOfDay(DateTime d) =>
    DateTime(d.year, d.month, d.day, 23, 59, 59, 999);
DateTime startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);

/// Window for a preset, ending at the end of [now]'s day.
DateWindow windowFor(CashFlowRange r, DateTime now, {DateWindow? custom}) {
  final today = startOfDay(now);
  final to = endOfDay(now);
  return switch (r) {
    CashFlowRange.days7 => (
      from: DateTime(today.year, today.month, today.day - 6),
      to: to,
    ),
    CashFlowRange.days30 => (
      from: DateTime(today.year, today.month, today.day - 29),
      to: to,
    ),
    CashFlowRange.months3 => (
      from: DateTime(today.year, today.month - 3, today.day),
      to: to,
    ),
    CashFlowRange.months6 => (
      from: DateTime(today.year, today.month - 6, today.day),
      to: to,
    ),
    CashFlowRange.year1 => (
      from: DateTime(today.year - 1, today.month, today.day),
      to: to,
    ),
    CashFlowRange.custom =>
      custom ?? (from: DateTime(today.year, today.month, 1), to: to),
  };
}

/// Calendar month containing [d] as an inclusive window.
DateWindow monthWindow(DateTime d) => (
  from: DateTime(d.year, d.month, 1),
  to: DateTime(
    d.year,
    d.month + 1,
    1,
  ).subtract(const Duration(milliseconds: 1)),
);

class PeriodTotals {
  const PeriodTotals(this.income, this.expense);
  final int income;
  final int expense;
  int get net => income - expense;
}

/// Sums income and expenses. Transfers are ignored so moving money between
/// accounts never counts as income or spending.
PeriodTotals totalsOf(Iterable<Transaction> txs) {
  var i = 0, e = 0;
  for (final t in txs) {
    if (t.type == 'income') {
      i += t.amountMinor;
    } else if (t.type == 'expense') {
      e += t.amountMinor;
    }
  }
  return PeriodTotals(i, e);
}

/// Relative change from [previous] to [current]; null when there is no base.
double? percentChange(int current, int previous) =>
    previous == 0 ? null : (current - previous) / previous;

enum Granularity { day, week, month }

Granularity granularityFor(DateTime from, DateTime to) {
  final days = to.difference(from).inDays + 1;
  if (days <= 31) return Granularity.day;
  if (days <= 130) return Granularity.week;
  return Granularity.month;
}

DateTime bucketStart(DateTime d, Granularity g, int weekStartDay) {
  switch (g) {
    case Granularity.day:
      return startOfDay(d);
    case Granularity.week:
      final back = (d.weekday - weekStartDay + 7) % 7;
      return DateTime(d.year, d.month, d.day - back);
    case Granularity.month:
      return DateTime(d.year, d.month, 1);
  }
}

DateTime nextBucket(DateTime s, Granularity g) => switch (g) {
  Granularity.day => DateTime(s.year, s.month, s.day + 1),
  Granularity.week => DateTime(s.year, s.month, s.day + 7),
  Granularity.month => DateTime(s.year, s.month + 1, 1),
};

class CashFlowPoint {
  CashFlowPoint(this.start);
  final DateTime start;
  int income = 0;
  int expense = 0;
}

/// Zero-filled income/expense buckets across [from]..[to].
List<CashFlowPoint> buildCashFlow(
  Iterable<Transaction> txs,
  DateTime from,
  DateTime to, {
  int weekStartDay = DateTime.monday,
}) {
  final g = granularityFor(from, to);
  final points = <DateTime, CashFlowPoint>{};
  var cursor = bucketStart(from, g, weekStartDay);
  while (!cursor.isAfter(to)) {
    points[cursor] = CashFlowPoint(cursor);
    cursor = nextBucket(cursor, g);
  }
  for (final t in txs) {
    if (t.occurredAt.isBefore(from) || t.occurredAt.isAfter(to)) continue;
    final p = points[bucketStart(t.occurredAt, g, weekStartDay)];
    if (p == null) continue;
    if (t.type == 'income') {
      p.income += t.amountMinor;
    } else if (t.type == 'expense') {
      p.expense += t.amountMinor;
    }
  }
  return points.values.toList();
}

class CategorySlice {
  const CategorySlice(this.categoryId, this.amountMinor);
  final String categoryId;
  final int amountMinor;
}

/// Expense totals per category, largest first. Split expenses contribute
/// their individual parts instead of the (category-less) parent amount.
///
/// With [parentOf] (`subcategory id -> parent id`) each subcategory's spending
/// is rolled up into its parent, so a parent's slice is the total of its own
/// and its subcategories' transactions. Every transaction or split part has
/// exactly one category, so nothing is counted twice. Without it the result is
/// per exact category (the subcategory breakdown).
List<CategorySlice> spendingByCategory(
  Iterable<Transaction> txs,
  Iterable<TransactionSplit> splits, {
  Map<String, String> parentOf = const {},
}) {
  String key(String id) => parentOf[id] ?? id;
  final splitsByTx = <String, List<TransactionSplit>>{};
  for (final s in splits) {
    (splitsByTx[s.transactionId] ??= []).add(s);
  }
  final totals = <String, int>{};
  for (final t in txs.where((t) => t.type == 'expense')) {
    final parts = splitsByTx[t.id];
    if (parts != null && parts.isNotEmpty) {
      for (final s in parts) {
        final k = key(s.categoryId);
        totals[k] = (totals[k] ?? 0) + s.amountMinor;
      }
    } else if (t.categoryId != null) {
      final k = key(t.categoryId!);
      totals[k] = (totals[k] ?? 0) + t.amountMinor;
    }
  }
  final out = [for (final e in totals.entries) CategorySlice(e.key, e.value)]
    ..sort((a, b) => b.amountMinor.compareTo(a.amountMinor));
  return out;
}

String greetingFor(DateTime now) {
  final h = now.hour;
  if (h < 5) return 'Good night';
  if (h < 12) return 'Good morning';
  if (h < 17) return 'Good afternoon';
  if (h < 22) return 'Good evening';
  return 'Good night';
}
