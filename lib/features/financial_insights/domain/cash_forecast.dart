import '../../../core/database/app_database.dart';
import '../../dashboard/domain/dashboard_calculations.dart';
import '../../recurring_transactions/domain/recurrence.dart';

class ForecastItem {
  const ForecastItem(this.date, this.label, this.amountMinor, this.source);
  final DateTime date;
  final String label;

  /// Positive = money in, negative = money out.
  final int amountMinor;

  /// Bill | Subscription | Recurring
  final String source;
}

class ForecastResult {
  const ForecastResult({
    required this.opening,
    required this.income,
    required this.expenses,
    required this.daily,
    required this.items,
    required this.days,
  });
  final int opening;
  final int income;
  final int expenses;
  final int days;
  final List<({DateTime day, int balance})> daily;
  final List<ForecastItem> items;

  int get closing => opening + income - expenses;
  int get lowest => daily.isEmpty
      ? opening
      : daily.map((d) => d.balance).reduce((a, b) => a < b ? a : b);
}

/// Projects cash for [days] starting today from what is already scheduled:
/// recurring income and expenses, bills and subscriptions. It does not guess
/// at everyday spending, so it is an estimate of known obligations only.
/// Overdue bills are assumed to be paid on the first day. Fixed deposits
/// and savings-goal allocations are not cash movements and are excluded.
ForecastResult buildForecast({
  required int opening,
  required DateTime from,
  required int days,
  required String currencyCode,
  required Iterable<Bill> bills,
  required Iterable<Subscription> subscriptions,
  required Iterable<RecurringRule> rules,
}) {
  final start = startOfDay(from);
  final end = endOfDay(DateTime(start.year, start.month, start.day + days - 1));
  final items = <ForecastItem>[];

  for (final b in bills.where(
    (b) => !b.isArchived && b.nextDue != null && b.currencyCode == currencyCode,
  )) {
    final due = b.nextDue!;
    if (due.isBefore(start)) {
      items.add(
        ForecastItem(start, '${b.name} (overdue)', -b.amountMinor, 'Bill'),
      );
      // Later cycles of an overdue recurring bill still fall in the window.
      if (b.recurrence != 'none') {
        final next = nextOccurrence(
          due,
          Frequency.parse(b.recurrence),
          customDays: b.customDays ?? 1,
          anchorDay: b.anchorDay,
        );
        for (final d in occurrencesBetween(
          next,
          Frequency.parse(b.recurrence),
          start,
          end,
          customDays: b.customDays ?? 1,
          anchorDay: b.anchorDay,
        )) {
          items.add(ForecastItem(d, b.name, -b.amountMinor, 'Bill'));
        }
      }
      continue;
    }
    final f = b.recurrence == 'none' ? null : Frequency.parse(b.recurrence);
    final dates = f == null
        ? (due.isAfter(end) ? <DateTime>[] : [due])
        : occurrencesBetween(
            due,
            f,
            start,
            end,
            customDays: b.customDays ?? 1,
            anchorDay: b.anchorDay,
          );
    for (final d in dates) {
      items.add(ForecastItem(d, b.name, -b.amountMinor, 'Bill'));
    }
  }

  for (final s in subscriptions.where(
    (s) => s.isActive && s.currencyCode == currencyCode,
  )) {
    for (final d in occurrencesBetween(
      s.nextRenewal,
      Frequency.parse(s.cycle),
      start,
      end,
      customDays: s.customDays ?? 1,
      anchorDay: s.anchorDay,
    )) {
      items.add(ForecastItem(d, s.name, -s.amountMinor, 'Subscription'));
    }
  }

  for (final r in rules.where(
    (r) => !r.isPaused && r.currencyCode == currencyCode,
  )) {
    for (final d in occurrencesBetween(
      r.nextDue,
      Frequency.parse(r.frequency),
      start,
      end,
      customDays: r.customDays ?? 1,
      anchorDay: r.startDate.day,
      until: r.endDate,
    )) {
      items.add(
        ForecastItem(
          d,
          r.name,
          r.type == 'income' ? r.amountMinor : -r.amountMinor,
          'Recurring',
        ),
      );
    }
  }

  items.sort((a, b) => a.date.compareTo(b.date));
  var income = 0, expenses = 0;
  for (final i in items) {
    if (i.amountMinor >= 0) {
      income += i.amountMinor;
    } else {
      expenses += -i.amountMinor;
    }
  }

  final daily = <({DateTime day, int balance})>[];
  var running = opening;
  var idx = 0;
  for (var n = 0; n < days; n++) {
    final day = DateTime(start.year, start.month, start.day + n);
    while (idx < items.length && startOfDay(items[idx].date) == day) {
      running += items[idx].amountMinor;
      idx++;
    }
    daily.add((day: day, balance: running));
  }

  return ForecastResult(
    opening: opening,
    income: income,
    expenses: expenses,
    daily: daily,
    items: items,
    days: days,
  );
}
