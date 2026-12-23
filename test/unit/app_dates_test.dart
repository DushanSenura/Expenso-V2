import 'dart:math' as math;
import 'dart:ui';

import 'package:expenso_v2/app/theme/app_colors.dart';
import 'package:expenso_v2/app/theme/theme_controller.dart';
import 'package:expenso_v2/core/utils/app_dates.dart';
import 'package:expenso_v2/features/settings/application/date_style_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final d = DateTime(2026, 12, 23, 14, 5); // a Wednesday
  tearDown(() => AppDates.style = DateStyle.system);

  String all() => [
    AppDates.date().format(d),
    AppDates.weekdayDate().format(d),
    AppDates.longDate().format(d),
    AppDates.monthDay().format(d),
    AppDates.weekdayMonthDay().format(d),
    AppDates.longMonthDay().format(d),
    AppDates.longWeekdayMonthDay().format(d),
    AppDates.numericMonthDay().format(d),
  ].join(' | ');

  test('device default matches the plain DateFormat output', () {
    expect(AppDates.date().format(d), 'Dec 23, 2026');
    expect(AppDates.weekdayDate().format(d), 'Wed, Dec 23, 2026');
    expect(AppDates.monthDay().format(d), 'Dec 23');
    expect(AppDates.numericMonthDay().format(d), '12/23');
  });

  test('day first', () {
    AppDates.style = DateStyle.dayFirst;
    expect(
      all(),
      '23 Dec 2026 | Wed, 23 Dec 2026 | Wednesday, 23 December 2026 | '
      '23 Dec | Wed, 23 Dec | 23 December | Wednesday, 23 December | 23/12',
    );
  });

  test('month first', () {
    AppDates.style = DateStyle.monthFirst;
    expect(
      all(),
      'Dec 23, 2026 | Wed, Dec 23, 2026 | Wednesday, December 23, 2026 | '
      'Dec 23 | Wed, Dec 23 | December 23 | Wednesday, December 23 | 12/23',
    );
  });

  test('year first (ISO)', () {
    AppDates.style = DateStyle.iso;
    expect(
      all(),
      '2026-12-23 | Wed, 2026-12-23 | Wednesday, 2026-12-23 | 12-23 | '
      'Wed, 12-23 | 12-23 | Wednesday, 12-23 | 12-23',
    );
  });

  test('a day number above 12 is never ambiguous in any style', () {
    for (final s in DateStyle.values) {
      AppDates.style = s;
      expect(AppDates.date().format(d), contains('23'), reason: s.name);
    }
  });

  test('time can be appended in every style', () {
    for (final s in DateStyle.values) {
      AppDates.style = s;
      expect(AppDates.date().add_jm().format(d), contains('2:05'));
    }
  });

  test('unknown or missing stored values fall back to the device default', () {
    expect(DateStyle.parse(null), DateStyle.system);
    expect(DateStyle.parse('martian'), DateStyle.system);
    expect(DateStyle.parse('iso'), DateStyle.iso);
  });

  group('preference', () {
    Future<ProviderContainer> make(Map<String, Object> initial) async {
      SharedPreferences.setMockInitialValues(initial);
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('defaults to the device format', () async {
      final c = await make({});
      expect(c.read(dateStyleProvider), DateStyle.system);
      expect(AppDates.style, DateStyle.system);
    });

    test('is saved, applied at once and restored on the next launch', () async {
      final c = await make({});
      await c.read(dateStyleProvider.notifier).set(DateStyle.iso);
      expect(AppDates.date().format(d), '2026-12-23');

      AppDates.style = DateStyle.system; // a fresh process
      final prefs = c.read(sharedPreferencesProvider);
      final again = await make({
        DateStyleController.key: prefs.getString(DateStyleController.key)!,
      });
      expect(again.read(dateStyleProvider), DateStyle.iso);
      expect(AppDates.date().format(d), '2026-12-23');
    });
  });

  group('reduced-transparency surfaces', () {
    double lum(Color c) {
      double f(double v) => v <= 0.03928
          ? v / 12.92
          : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
      return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
    }

    double ratio(Color a, Color b) {
      final x = lum(a), y = lum(b);
      return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
    }

    for (final (name, p) in [
      ('light', ExpensoPalette.light),
      ('dark', ExpensoPalette.dark),
    ]) {
      test('$name: text is readable on the opaque card (WCAG AA)', () {
        expect(ratio(p.textPrimary, p.solidFill), greaterThanOrEqualTo(4.5));
        expect(ratio(p.textSecondary, p.solidFill), greaterThanOrEqualTo(4.5));
      });
      test('$name: the card outline is visible (3:1) on page and card', () {
        expect(ratio(p.solidBorder, p.background), greaterThanOrEqualTo(3));
        expect(ratio(p.solidBorder, p.solidFill), greaterThanOrEqualTo(3));
      });
      test('$name: the opaque fill really is opaque', () {
        expect(p.solidFill.a, 1.0);
        expect(p.solidBorder.a, 1.0);
      });
    }
  });
}
