import 'package:expenso_v2/design_system/clay/clay_button.dart';
import 'package:expenso_v2/design_system/glass/glass_navigation.dart';
import 'package:expenso_v2/features/shell/presentation/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_harness.dart';

void main() {
  group('responsive shell', () {
    test('size classes', () {
      expect(shellSizeFor(390), ShellSize.compact);
      expect(shellSizeFor(719), ShellSize.compact);
      expect(shellSizeFor(720), ShellSize.medium);
      expect(shellSizeFor(1099), ShellSize.medium);
      expect(shellSizeFor(1100), ShellSize.expanded);
    });

    testWidgets('phone: glass bottom bar and a central quick-action button', (
      tester,
    ) async {
      await pumpExpenso(tester, size: const Size(400, 900));
      expect(find.byType(GlassNavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      // Home has a "More" button instead of a floating one.
      expect(find.byTooltip('Quick actions'), findsNothing);
      expect(find.text('More'), findsWidgets);
    });

    testWidgets('tablet: compact rail; desktop: extended sidebar', (
      tester,
    ) async {
      await pumpExpenso(tester, size: const Size(820, 900));
      var rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.extended, isFalse);
      expect(find.byType(GlassNavigationBar), findsNothing);

      await pumpExpenso(tester, size: const Size(1400, 900));
      rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.extended, isTrue);
    });

    testWidgets('desktop dashboard uses two columns', (tester) async {
      await pumpExpenso(tester, size: const Size(1400, 1000));
      final balance = tester.getTopLeft(find.text('Total Balance')).dx;
      final quick = tester
          .getTopLeft(find.text('Expense'))
          .dx; // second section sits in the right column
      expect(quick, greaterThan(balance + 200));
    });

    testWidgets('quick actions sheet opens and navigates', (tester) async {
      await pumpExpenso(tester);
      await tester.tap(find.widgetWithText(ClayButton, 'More'));
      await tester.pumpAndSettle();
      // Expense and Income are already on Home, so the menu leaves them out.
      expect(find.text('Add expense'), findsNothing);
      expect(find.text('Add income'), findsNothing);
      expect(find.text('Transfer money'), findsOneWidget);
      expect(find.text('New savings goal'), findsOneWidget);
      await tester.tap(find.text('Add subscription'));
      await tester.pumpAndSettle();
      expect(find.text('New subscription'), findsOneWidget);
    });
  });

  group('desktop keyboard shortcuts', () {
    testWidgets('Ctrl+4 opens Goals, Ctrl+1 returns Home', (tester) async {
      await pumpExpenso(tester, size: const Size(1400, 900));
      expect(find.text('Total Balance'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('Savings goals'), findsWidgets);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('Total Balance'), findsOneWidget);
    });

    testWidgets('Ctrl+Shift+N opens quick actions', (tester) async {
      await pumpExpenso(tester, size: const Size(1400, 900));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('Quick actions'), findsWidgets);
      expect(find.text('Add income'), findsOneWidget);
    });
  });

  group('reduced motion', () {
    bool reduced(WidgetTester tester) => MediaQuery.of(
      tester.element(find.byType(Scaffold).first),
    ).disableAnimations;

    testWidgets('in-app switch turns it on', (tester) async {
      await pumpExpenso(tester);
      expect(reduced(tester), isFalse);
      await pumpExpenso(tester, prefs: {'reduce_motion': true});
      expect(reduced(tester), isTrue);
    });

    testWidgets('system setting turns it on', (tester) async {
      await pumpExpenso(tester, systemReduceMotion: true);
      expect(reduced(tester), isTrue);
    });

    testWidgets('reduce transparency forces solid glass surfaces', (
      tester,
    ) async {
      await pumpExpenso(tester, prefs: {'reduce_transparency': true});
      expect(
        MediaQuery.of(tester.element(find.byType(Scaffold).first)).highContrast,
        isTrue,
      );
    });

    testWidgets('tab changes are instant under reduced motion', (tester) async {
      await pumpExpenso(tester, prefs: {'reduce_motion': true});
      await tester.tap(find.text('Goals'));
      await tester.pump(); // a single frame, no animation time
      expect(find.text('Savings goals'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
