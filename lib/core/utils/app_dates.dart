import 'package:intl/intl.dart';

/// How dates are written across the app (a display preference only: stored
/// values, backups and CSV exports stay in fixed, unambiguous formats).
enum DateStyle {
  /// Follows the device language and region.
  system('Device default'),

  /// 23 Dec 2026
  dayFirst('Day first'),

  /// Dec 23, 2026
  monthFirst('Month first'),

  /// 2026-12-23
  iso('Year first (ISO)');

  const DateStyle(this.label);
  final String label;

  static DateStyle parse(String? name) => DateStyle.values.firstWhere(
    (s) => s.name == name,
    orElse: () => DateStyle.system,
  );
}

/// Drop-in replacements for the `DateFormat` skeleton constructors the app
/// uses, honouring the user's [DateStyle]. Formats that carry no day/month
/// ordering (month names, weekdays, times) stay as plain `DateFormat`.
///
/// The style is app-wide state set by the settings controller; the app
/// rebuilds when it changes.
class AppDates {
  const AppDates._();

  static DateStyle style = DateStyle.system;

  static DateFormat _pick({
    required DateFormat Function() system,
    required String dayFirst,
    required String monthFirst,
    required String iso,
  }) => switch (style) {
    DateStyle.system => system(),
    DateStyle.dayFirst => DateFormat(dayFirst),
    DateStyle.monthFirst => DateFormat(monthFirst),
    DateStyle.iso => DateFormat(iso),
  };

  /// Dec 23, 2026
  static DateFormat date() => _pick(
    system: DateFormat.yMMMd,
    dayFirst: 'd MMM y',
    monthFirst: 'MMM d, y',
    iso: 'yyyy-MM-dd',
  );

  /// Wed, Dec 23, 2026
  static DateFormat weekdayDate() => _pick(
    system: DateFormat.yMMMEd,
    dayFirst: 'EEE, d MMM y',
    monthFirst: 'EEE, MMM d, y',
    iso: 'EEE, yyyy-MM-dd',
  );

  /// Wednesday, December 23, 2026
  static DateFormat longDate() => _pick(
    system: DateFormat.yMMMMEEEEd,
    dayFirst: 'EEEE, d MMMM y',
    monthFirst: 'EEEE, MMMM d, y',
    iso: 'EEEE, yyyy-MM-dd',
  );

  /// Dec 23
  static DateFormat monthDay() => _pick(
    system: DateFormat.MMMd,
    dayFirst: 'd MMM',
    monthFirst: 'MMM d',
    iso: 'MM-dd',
  );

  /// Wed, Dec 23
  static DateFormat weekdayMonthDay() => _pick(
    system: DateFormat.MMMEd,
    dayFirst: 'EEE, d MMM',
    monthFirst: 'EEE, MMM d',
    iso: 'EEE, MM-dd',
  );

  /// December 23
  static DateFormat longMonthDay() => _pick(
    system: DateFormat.MMMMd,
    dayFirst: 'd MMMM',
    monthFirst: 'MMMM d',
    iso: 'MM-dd',
  );

  /// Wednesday, December 23
  static DateFormat longWeekdayMonthDay() => _pick(
    system: DateFormat.MMMMEEEEd,
    dayFirst: 'EEEE, d MMMM',
    monthFirst: 'EEEE, MMMM d',
    iso: 'EEEE, MM-dd',
  );

  /// 12/23
  static DateFormat numericMonthDay() => _pick(
    system: DateFormat.Md,
    dayFirst: 'd/M',
    monthFirst: 'M/d',
    iso: 'MM-dd',
  );
}
