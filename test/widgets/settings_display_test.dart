import 'package:expenso_v2/app/theme/app_theme.dart';
import 'package:expenso_v2/core/utils/app_dates.dart';
import 'package:expenso_v2/design_system/glass/glass_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_harness.dart';

void main() {
  tearDown(() => AppDates.style = DateStyle.system);

  Widget host({required bool reduce}) => MaterialApp(
    theme: AppTheme.light(),
    home: MediaQuery(
      data: MediaQueryData(highContrast: reduce),
      child: const Scaffold(body: GlassCard(child: Text('card'))),
    ),
  );

  bool hasBlur(WidgetTester t) => t
      .widgetList<BackdropFilter>(find.byType(BackdropFilter))
      .any((_) => true);

  testWidgets('glass cards blur normally', (tester) async {
    await tester.pumpWidget(host(reduce: false));
    expect(hasBlur(tester), isTrue);
  });

  testWidgets('reduced transparency: no blur, opaque fill, visible outline', (
    tester,
  ) async {
    await tester.pumpWidget(host(reduce: true));
    expect(hasBlur(tester), isFalse);
    final box = tester.widget<Container>(
      find.descendant(
        of: find.byType(GlassCard),
        matching: find.byType(Container),
      ),
    );
    final deco = box.decoration! as BoxDecoration;
    expect(deco.gradient, isNull);
    expect(deco.color!.a, 1.0);
    final side = (deco.border! as Border).top;
    expect(side.width, greaterThanOrEqualTo(1.5));
    expect(side.color.a, 1.0);
  });

  testWidgets('the whole app goes blur-free with the setting on', (
    tester,
  ) async {
    await pumpExpenso(tester, prefs: {'reduce_transparency': true});
    expect(hasBlur(tester), isFalse);
  });

  testWidgets('a saved date style is applied from the first screen', (
    tester,
  ) async {
    await pumpExpenso(tester, prefs: {'date_style': 'iso'});
    final now = DateTime.now();
    expect(AppDates.style, DateStyle.iso);
    expect(
      find.text(AppDates.longWeekdayMonthDay().format(now)),
      findsOneWidget,
    );
    expect(find.textContaining('-'), findsWidgets);
  });

  testWidgets('changing the date format updates screens already open', (
    tester,
  ) async {
    await pumpExpenso(tester);
    final now = DateTime.now();
    final before = AppDates.longWeekdayMonthDay().format(now);
    expect(find.text(before), findsOneWidget);

    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    expect(find.text('Date format'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<DateStyle>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Year first (ISO)').last);
    await tester.pumpAndSettle();

    expect(AppDates.style, DateStyle.iso);
    expect(
      find.text('Example: 2026-12-23'),
      findsOneWidget,
    ); // the settings card itself

    // The Dashboard tab was built before the change; it must follow too.
    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    final after = AppDates.longWeekdayMonthDay().format(now);
    expect(after, isNot(before));
    expect(find.text(after), findsOneWidget);
  });
}
