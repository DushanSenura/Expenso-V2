enum Frequency {
  daily('Daily'),
  weekly('Weekly'),
  monthly('Monthly'),
  quarterly('Quarterly'),
  yearly('Yearly'),
  custom('Custom');

  const Frequency(this.label);
  final String label;

  static Frequency parse(String s) =>
      values.firstWhere((f) => f.name == s, orElse: () => monthly);
}

int _daysIn(int year, int month) => DateTime(year, month + 1, 0).day;

/// Adds [months] to [d], clamping the day to the target month's length and
/// preferring [anchorDay] so Jan 31 -> Feb 28 -> Mar 31 (not Mar 28).
DateTime addMonths(DateTime d, int months, {int? anchorDay}) {
  final total = d.year * 12 + (d.month - 1) + months;
  final y = total ~/ 12;
  final m = total % 12 + 1;
  final day = (anchorDay ?? d.day).clamp(1, _daysIn(y, m));
  return DateTime(y, m, day);
}

/// The occurrence after [from]. [customDays] applies to [Frequency.custom].
DateTime nextOccurrence(
  DateTime from,
  Frequency f, {
  int customDays = 1,
  int? anchorDay,
}) {
  switch (f) {
    case Frequency.daily:
      return DateTime(from.year, from.month, from.day + 1);
    case Frequency.weekly:
      return DateTime(from.year, from.month, from.day + 7);
    case Frequency.monthly:
      return addMonths(from, 1, anchorDay: anchorDay);
    case Frequency.quarterly:
      return addMonths(from, 3, anchorDay: anchorDay);
    case Frequency.yearly:
      return addMonths(from, 12, anchorDay: anchorDay);
    case Frequency.custom:
      return DateTime(
        from.year,
        from.month,
        from.day + (customDays < 1 ? 1 : customDays),
      );
  }
}

/// Occurrences in [from]..[to] (inclusive) of a series whose next occurrence
/// is [first]. Capped by [limit] to stay safe on very long ranges.
List<DateTime> occurrencesBetween(
  DateTime first,
  Frequency f,
  DateTime from,
  DateTime to, {
  int customDays = 1,
  int? anchorDay,
  DateTime? until,
  int limit = 1000,
}) {
  final out = <DateTime>[];
  var d = first;
  var guard = 0;
  while (!d.isAfter(to) && guard++ < 100000) {
    if (until != null && d.isAfter(until)) break;
    if (!d.isBefore(from)) {
      out.add(d);
      if (out.length >= limit) break;
    }
    d = nextOccurrence(d, f, customDays: customDays, anchorDay: anchorDay);
  }
  return out;
}

/// Cost of a recurring amount expressed per month (rounded to minor units).
int monthlyEquivalent(int amountMinor, Frequency f, {int customDays = 30}) {
  const daysPerMonth = 30.4375;
  final v = switch (f) {
    Frequency.daily => amountMinor * daysPerMonth,
    Frequency.weekly => amountMinor * 52 / 12,
    Frequency.monthly => amountMinor.toDouble(),
    Frequency.quarterly => amountMinor / 3,
    Frequency.yearly => amountMinor / 12,
    Frequency.custom =>
      amountMinor * daysPerMonth / (customDays < 1 ? 1 : customDays),
  };
  return v.round();
}

int annualEquivalent(int amountMinor, Frequency f, {int customDays = 30}) =>
    switch (f) {
      Frequency.yearly => amountMinor,
      Frequency.quarterly => amountMinor * 4,
      Frequency.monthly => amountMinor * 12,
      _ => monthlyEquivalent(amountMinor, f, customDays: customDays) * 12,
    };

/// Whole days from [from]'s date to [to]'s date (negative when past).
int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;
